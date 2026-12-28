#if defined(__ANDROID__) && defined(SKY_RENDER_TEST_HEADLESS)
#error SKY_RENDER_TEST_HEADLESS is restricted to host verification builds
#endif

#if defined(__ANDROID__) || defined(SKY_RENDER_TEST_HEADLESS)

#include <sky/render.hpp>
#include "shaders/mesh_spirv.hpp"

#ifdef __ANDROID__
#include <android/native_window.h>
#ifndef VK_USE_PLATFORM_ANDROID_KHR
#define VK_USE_PLATFORM_ANDROID_KHR
#endif
#endif
#include <vulkan/vulkan.h>

#include <algorithm>
#include <array>
#include <cstring>
#include <cmath>
#include <limits>
#include <optional>
#include <stdexcept>
#include <utility>
#include <type_traits>
#include <vector>

namespace sky::render {
namespace {

static_assert(std::is_standard_layout_v<Vertex> && std::is_trivially_copyable_v<Vertex>);
static_assert(sizeof(Vec3) == 3 * sizeof(float));
static_assert(sizeof(Matrix4) == 64);
static_assert(static_cast<uint32_t>(SurfaceTransform::Identity)==VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR &&
              static_cast<uint32_t>(SurfaceTransform::Rotate90)==VK_SURFACE_TRANSFORM_ROTATE_90_BIT_KHR &&
              static_cast<uint32_t>(SurfaceTransform::Rotate180)==VK_SURFACE_TRANSFORM_ROTATE_180_BIT_KHR &&
              static_cast<uint32_t>(SurfaceTransform::Rotate270)==VK_SURFACE_TRANSFORM_ROTATE_270_BIT_KHR &&
              static_cast<uint32_t>(SurfaceTransform::Mirror)==VK_SURFACE_TRANSFORM_HORIZONTAL_MIRROR_BIT_KHR &&
              static_cast<uint32_t>(SurfaceTransform::MirrorRotate90)==VK_SURFACE_TRANSFORM_HORIZONTAL_MIRROR_ROTATE_90_BIT_KHR &&
              static_cast<uint32_t>(SurfaceTransform::MirrorRotate180)==VK_SURFACE_TRANSFORM_HORIZONTAL_MIRROR_ROTATE_180_BIT_KHR &&
              static_cast<uint32_t>(SurfaceTransform::MirrorRotate270)==VK_SURFACE_TRANSFORM_HORIZONTAL_MIRROR_ROTATE_270_BIT_KHR &&
              static_cast<uint32_t>(SurfaceTransform::Inherit)==VK_SURFACE_TRANSFORM_INHERIT_BIT_KHR);

struct alignas(16) DrawConstants {
    Matrix4 view_projection;
    std::array<float,4> camera_lighting;
    std::array<float,4> fog_color_density;
};
static_assert(sizeof(DrawConstants) == 96 && offsetof(DrawConstants,camera_lighting) == 64 &&
              offsetof(DrawConstants,fog_color_density) == 80);

class VkFailure final : public std::runtime_error {
public:
    VkFailure(const char* operation, VkResult result)
        : std::runtime_error(std::string(operation) + " failed (VkResult " +
                             std::to_string(static_cast<int>(result)) + ")"), result(result) {}
    VkResult result;
};

void check(VkResult result, const char* operation) {
    if (result != VK_SUCCESS) throw VkFailure(operation, result);
}

// Counted Vulkan queries may return INCOMPLETE if enumeration changes.
template<typename T, typename Query>
std::vector<T> enumerate(Query query, const char* operation) {
    for (unsigned attempt = 0; attempt < 4; ++attempt) {
        uint32_t count = 0;
        check(query(&count, nullptr), operation);
        if (count > 65'536) throw std::runtime_error("unreasonable Vulkan enumeration count");
        if (count == 0) return {};
        std::vector<T> items(count);
        VkResult result = query(&count, items.data());
        if (result == VK_INCOMPLETE) continue;
        check(result, operation);
        if (count > items.size()) throw std::runtime_error("invalid Vulkan enumeration count");
        items.resize(count);
        return items;
    }
    throw std::runtime_error(std::string(operation) + " enumeration failed to stabilize");
}

bool has_extension(const std::vector<VkExtensionProperties>& list, const char* name) {
    return std::any_of(list.begin(),list.end(),[&](const auto& ext) {
        return std::strcmp(ext.extensionName, name) == 0;
    });
}

VkSurfaceFormatKHR surface_format(const std::vector<VkSurfaceFormatKHR>& formats) {
    if (formats.empty()) throw std::runtime_error("surface has no formats");
    if (formats.size() == 1 && formats.front().format == VK_FORMAT_UNDEFINED)
        return {VK_FORMAT_R8G8B8A8_SRGB, formats.front().colorSpace};
    for (VkFormat desired : {VK_FORMAT_R8G8B8A8_SRGB, VK_FORMAT_B8G8R8A8_SRGB,
                              VK_FORMAT_R8G8B8A8_UNORM, VK_FORMAT_B8G8R8A8_UNORM}) {
        for (const auto& f : formats)
            if (f.format == desired && f.colorSpace == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR) return f;
    }
    return formats.front();
}

struct MipLevel {
    uint32_t width,height;
    VkDeviceSize offset,size;
};
std::vector<MipLevel> mip_layout(uint32_t width,uint32_t height) {
    std::vector<MipLevel> levels;
    const auto count=texture_mip_levels(width,height);
    levels.reserve(count);
    VkDeviceSize offset=0;
    for (uint32_t level=0;level<count;++level) {
        const VkDeviceSize size=VkDeviceSize(width)*height*4;
        levels.push_back({width,height,offset,size});
        offset+=size;
        width=std::max(1u,width/2);height=std::max(1u,height/2);
    }
    return levels;
}

// Gamma-aware box filtering with an integer linear-light LUT. The alpha
// channel is averaged linearly; non-sRGB maps retain direct byte averaging.
// This is base-color mip generation, not authored material mip reconstruction.
struct SrgbTables {
    std::array<uint16_t,256> to_linear{};
    std::array<uint8_t,65536> from_linear{};
    SrgbTables() {
        for (std::size_t i=0;i<to_linear.size();++i) {
            const double x=double(i)/255;
            const double y=x<=.04045?x/12.92:std::pow((x+.055)/1.055,2.4);
            to_linear[i]=static_cast<uint16_t>(std::lround(65535*y));
        }
        for (std::size_t i=0;i<from_linear.size();++i) {
            const double x=double(i)/65535;
            const double y=x<=.0031308?12.92*x:1.055*std::pow(x,1/2.4)-.055;
            from_linear[i]=static_cast<uint8_t>(std::clamp(std::lround(255*y),0L,255L));
        }
    }
};

std::vector<uint8_t> make_mip_tail(const TextureImage& texture,const std::vector<MipLevel>& levels) {
    if (levels.size()<=1) return {};
    const auto base=levels[0].size;
    const auto total=levels.back().offset+levels.back().size;
    std::vector<uint8_t> tail(static_cast<std::size_t>(total-base));
    static const SrgbTables gamma;
    for (std::size_t level=1;level<levels.size();++level) {
        const auto& src=levels[level-1];const auto& dest=levels[level];
        const uint8_t* input=level==1 ? texture.rgba8.data() : tail.data()+src.offset-base;
        uint8_t* output=tail.data()+dest.offset-base;
        for (uint32_t y=0;y<dest.height;++y) {
            // Area partition also retains odd final rows and columns. Each
            // output averages at most a 3x3 source box.
            const uint32_t y0=y*src.height/dest.height,y1=(y+1)*src.height/dest.height;
            for (uint32_t x=0;x<dest.width;++x) {
                const uint32_t x0=x*src.width/dest.width,x1=(x+1)*src.width/dest.width;
                uint32_t sum[4]{};
                const uint32_t samples=(x1-x0)*(y1-y0);
                for (uint32_t sy=y0;sy<y1;++sy) for (uint32_t sx=x0;sx<x1;++sx) {
                    const uint8_t* p=input+(std::size_t(sy)*src.width+sx)*4;
                    for (int c=0;c<3;++c) sum[c]+=texture.srgb?gamma.to_linear[p[c]]:p[c];
                    sum[3]+=p[3];
                }
                auto* out=output+(std::size_t(y)*dest.width+x)*4;
                for (int c=0;c<4;++c) {
                    const auto value=(sum[c]+samples/2)/samples;
                    out[c]=(texture.srgb&&c<3)?gamma.from_linear[value]:static_cast<uint8_t>(value);
                }
            }
        }
    }
    return tail;
}

bool has_stencil(VkFormat format) {
    return format == VK_FORMAT_D24_UNORM_S8_UINT || format == VK_FORMAT_D32_SFLOAT_S8_UINT ||
           format == VK_FORMAT_D16_UNORM_S8_UINT;
}

constexpr uint64_t kWaitNs = 100'000'000; // 100 ms: allow the NativeActivity loop to process events.
constexpr uint32_t kMissingQueue = std::numeric_limits<uint32_t>::max();

#ifdef __ANDROID__
using NativeWindow = ANativeWindow;
void acquire_window(NativeWindow* window) { ANativeWindow_acquire(window); }
void release_window(NativeWindow* window) { ANativeWindow_release(window); }
int32_t window_width(NativeWindow* window) { return ANativeWindow_getWidth(window); }
int32_t window_height(NativeWindow* window) { return ANativeWindow_getHeight(window); }
#else
using NativeWindow = HeadlessTestWindow;
void acquire_window(NativeWindow*) {}
void release_window(NativeWindow*) {}
int32_t window_width(NativeWindow* window) { return window->width; }
int32_t window_height(NativeWindow* window) { return window->height; }
#endif

} // namespace

struct Renderer::Impl {
    NativeWindow* window = nullptr;
    VkInstance instance = VK_NULL_HANDLE;
    VkSurfaceKHR surface = VK_NULL_HANDLE;
    VkPhysicalDevice physical = VK_NULL_HANDLE;
    VkDevice device = VK_NULL_HANDLE;
    VkPhysicalDeviceMemoryProperties memory_properties{};
    VkQueue graphics = VK_NULL_HANDLE;
    VkQueue present = VK_NULL_HANDLE;
    uint32_t graphics_family = kMissingQueue, present_family = kMissingQueue;
    VkCommandPool command_pool = VK_NULL_HANDLE;
    VkCommandBuffer command = VK_NULL_HANDLE;
    VkFence fence = VK_NULL_HANDLE;
    VkSemaphore acquired = VK_NULL_HANDLE;

    struct SwapImage {
        VkImage image = VK_NULL_HANDLE; // owned by swapchain
        VkImageView view = VK_NULL_HANDLE;
        VkFramebuffer framebuffer = VK_NULL_HANDLE;
        // Presentation wait semaphores are indexed by acquired image, NOT
        // by frame. Acquiring the same image confirms its previous present
        // wait has completed before this semaphore is signaled again.
        VkSemaphore finished = VK_NULL_HANDLE;
    };
    VkSwapchainKHR swapchain = VK_NULL_HANDLE;
    VkExtent2D extent{};
    SurfaceLayout surface_layout{};
    VkFormat color_format = VK_FORMAT_UNDEFINED;
    VkFormat depth_format = VK_FORMAT_UNDEFINED;
    std::vector<SwapImage> images;
    VkRenderPass render_pass = VK_NULL_HANDLE;
    VkPipelineLayout pipeline_layout = VK_NULL_HANDLE;
    VkPipeline pipeline = VK_NULL_HANDLE;

    // Single graphics submission in flight: shared depth attachment is safe
    // because a graphics fence is waited before the next submission.
    VkImage depth = VK_NULL_HANDLE;
    VkImageView depth_view = VK_NULL_HANDLE;
    VkDeviceMemory depth_memory = VK_NULL_HANDLE;

    struct Buffer {
        VkBuffer buffer = VK_NULL_HANDLE;
        VkDeviceMemory memory = VK_NULL_HANDLE;
        VkDeviceSize capacity = 0;
        void* mapped = nullptr;
        bool coherent = false;
    };
    Buffer vertices, indices, dynamic_vertices, dynamic_indices, texture_staging;
    struct GpuTexture {
        VkImage image = VK_NULL_HANDLE;
        VkDeviceMemory memory = VK_NULL_HANDLE;
        VkImageView view = VK_NULL_HANDLE;
        VkDescriptorSet descriptor = VK_NULL_HANDLE;
        // Exact comparison prevents stale textures on legacy draw() when
        // callers mutate the byte array in place. Static probes skip this
        // via draw_cached(), bounded by the scene texture budget.
        TextureImage original;
        std::vector<MipLevel> levels;
    };
    VkDescriptorSetLayout texture_layout = VK_NULL_HANDLE;
    VkDescriptorPool texture_pool = VK_NULL_HANDLE;
    VkSampler linear_sampler = VK_NULL_HANDLE, nearest_sampler = VK_NULL_HANDLE;
    GpuTexture white;
    std::vector<GpuTexture> textures;
    uint32_t device_max_texture_dimension = 0;

    // Static-scene cache: revision is caller-owned; additional identity and
    // element-count checks catch common accidental changes.
    std::optional<uint64_t> cached_revision;
    const SceneFrame* cached_frame = nullptr;
    const Vertex* cached_vertices = nullptr;
    const uint32_t* cached_indices = nullptr;
    const MeshBatch* cached_batches = nullptr;
    const TextureImage* cached_textures = nullptr;
    size_t cached_vertex_count = 0, cached_index_count = 0,
           cached_batch_count = 0, cached_texture_count = 0;
#ifdef SKY_RENDER_TEST_HEADLESS
    Buffer readback;
    HeadlessTestStats test_stats;
#endif

    bool active = false;
    bool rebuild = true;
    bool surface_lost = false;
    std::string error;

    ~Impl() { release(); }

    void fail(const std::exception& e) {
        error = e.what();
        if (const auto* vk = dynamic_cast<const VkFailure*>(&e))
            surface_lost = vk->result == VK_ERROR_SURFACE_LOST_KHR;
        active = false;
    }

    void destroy_buffer(Buffer& b) noexcept {
        if (b.mapped) vkUnmapMemory(device, b.memory);
        if (b.buffer) vkDestroyBuffer(device, b.buffer, nullptr);
        if (b.memory) vkFreeMemory(device, b.memory, nullptr);
        b = {};
    }

    void destroy_texture(GpuTexture& texture) noexcept {
        if (texture.descriptor && texture_pool)
            (void)vkFreeDescriptorSets(device,texture_pool,1,&texture.descriptor);
        if (texture.view) vkDestroyImageView(device,texture.view,nullptr);
        if (texture.image) vkDestroyImage(device,texture.image,nullptr);
        if (texture.memory) vkFreeMemory(device,texture.memory,nullptr);
        texture = {};
    }

    void destroy_texture_system() noexcept {
        for (auto& texture : textures) destroy_texture(texture);
        textures.clear();
        destroy_texture(white);
        if (linear_sampler) vkDestroySampler(device,linear_sampler,nullptr);
        if (nearest_sampler) vkDestroySampler(device,nearest_sampler,nullptr);
        if (texture_pool) vkDestroyDescriptorPool(device,texture_pool,nullptr);
        if (texture_layout) vkDestroyDescriptorSetLayout(device,texture_layout,nullptr);
        linear_sampler = nearest_sampler = VK_NULL_HANDLE;
        texture_pool = VK_NULL_HANDLE;
        texture_layout = VK_NULL_HANDLE;
        destroy_buffer(texture_staging);
    }

    void destroy_swapchain() noexcept {
        if (!device) return;
        for (const auto& image : images) {
            if (image.framebuffer) vkDestroyFramebuffer(device,image.framebuffer,nullptr);
            if (image.view) vkDestroyImageView(device,image.view,nullptr);
            if (image.finished) vkDestroySemaphore(device,image.finished,nullptr);
        }
        images.clear();
        if (pipeline) vkDestroyPipeline(device,pipeline,nullptr);
        if (pipeline_layout) vkDestroyPipelineLayout(device,pipeline_layout,nullptr);
        if (render_pass) vkDestroyRenderPass(device,render_pass,nullptr);
        if (depth_view) vkDestroyImageView(device,depth_view,nullptr);
        if (depth) vkDestroyImage(device,depth,nullptr);
        if (depth_memory) vkFreeMemory(device,depth_memory,nullptr);
        if (swapchain) vkDestroySwapchainKHR(device,swapchain,nullptr);
        pipeline = VK_NULL_HANDLE;
        pipeline_layout = VK_NULL_HANDLE;
        render_pass = VK_NULL_HANDLE;
        depth_view = VK_NULL_HANDLE;
        depth = VK_NULL_HANDLE;
        depth_memory = VK_NULL_HANDLE;
        swapchain = VK_NULL_HANDLE;
        extent = {};
        surface_layout = {};
        color_format = VK_FORMAT_UNDEFINED;
        depth_format = VK_FORMAT_UNDEFINED;
    }

    void release() noexcept {
        if (device) {
            // Conservative Vulkan 1.0 lifecycle boundary; wait all device
            // queues before destroying the window-associated resources.
            (void)vkDeviceWaitIdle(device);
            destroy_swapchain();
            destroy_buffer(vertices);
            destroy_buffer(indices);
            destroy_buffer(dynamic_vertices);
            destroy_buffer(dynamic_indices);
            destroy_texture_system();
#ifdef SKY_RENDER_TEST_HEADLESS
            destroy_buffer(readback);
#endif
            if (acquired) vkDestroySemaphore(device,acquired,nullptr);
            if (fence) vkDestroyFence(device,fence,nullptr);
            if (command_pool) vkDestroyCommandPool(device,command_pool,nullptr);
            vkDestroyDevice(device,nullptr);
        }
        if (surface && instance) vkDestroySurfaceKHR(instance,surface,nullptr);
        if (instance) vkDestroyInstance(instance,nullptr);
        if (window) release_window(window);
        window = nullptr;
        instance = VK_NULL_HANDLE;
        surface = VK_NULL_HANDLE;
        physical = VK_NULL_HANDLE;
        device = VK_NULL_HANDLE;
        graphics = present = VK_NULL_HANDLE;
        graphics_family = present_family = kMissingQueue;
        command_pool = VK_NULL_HANDLE;
        command = VK_NULL_HANDLE;
        fence = VK_NULL_HANDLE;
        acquired = VK_NULL_HANDLE;
        active = false;
        surface_lost = false;
        rebuild = true;
        cached_revision.reset();
        cached_frame = nullptr;
        cached_vertices = nullptr;
        cached_indices = nullptr;
        cached_batches = nullptr;
        cached_textures = nullptr;
        cached_vertex_count = cached_index_count = cached_batch_count = cached_texture_count = 0;
        device_max_texture_dimension = 0;
#ifdef SKY_RENDER_TEST_HEADLESS
        test_stats = {};
#endif
    }

    uint32_t memory_type(uint32_t bits, VkMemoryPropertyFlags required,
                         VkMemoryPropertyFlags preferred = 0) const {
        uint32_t fallback = kMissingQueue;
        for (uint32_t i = 0; i < memory_properties.memoryTypeCount; ++i) {
            if (!(bits & (uint32_t{1} << i))) continue;
            const auto flags = memory_properties.memoryTypes[i].propertyFlags;
            if ((flags & required) != required) continue;
            if ((flags & preferred) == preferred) return i;
            if (fallback == kMissingQueue) fallback = i;
        }
        if (fallback != kMissingQueue) return fallback;
        throw std::runtime_error("no suitable Vulkan memory type");
    }

    void create_instance() {
        auto props = enumerate<VkExtensionProperties>(
            [](uint32_t* n, VkExtensionProperties* x) {
                return vkEnumerateInstanceExtensionProperties(nullptr,n,x);
            },"vkEnumerateInstanceExtensionProperties");
        const std::array extensions{VK_KHR_SURFACE_EXTENSION_NAME,
#ifdef __ANDROID__
                                    VK_KHR_ANDROID_SURFACE_EXTENSION_NAME
#else
                                    VK_EXT_HEADLESS_SURFACE_EXTENSION_NAME
#endif
        };
        for (const char* ext : extensions)
            if (!has_extension(props,ext)) throw std::runtime_error(std::string("missing Vulkan extension: ") + ext);
        VkApplicationInfo app{VK_STRUCTURE_TYPE_APPLICATION_INFO};
        app.pApplicationName = "Sky native interoperability";
        app.applicationVersion = VK_MAKE_VERSION(0,1,0);
        app.pEngineName = "Sky native";
        app.engineVersion = VK_MAKE_VERSION(0,1,0);
        app.apiVersion = VK_API_VERSION_1_0;
        VkInstanceCreateInfo ci{VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO};
        ci.pApplicationInfo = &app;
        ci.enabledExtensionCount = static_cast<uint32_t>(extensions.size());
        ci.ppEnabledExtensionNames = extensions.data();
        check(vkCreateInstance(&ci,nullptr,&instance),"vkCreateInstance");
#ifdef __ANDROID__
        VkAndroidSurfaceCreateInfoKHR surface_ci{VK_STRUCTURE_TYPE_ANDROID_SURFACE_CREATE_INFO_KHR};
        surface_ci.window = window;
        check(vkCreateAndroidSurfaceKHR(instance,&surface_ci,nullptr,&surface),"vkCreateAndroidSurfaceKHR");
#else
        VkHeadlessSurfaceCreateInfoEXT surface_ci{VK_STRUCTURE_TYPE_HEADLESS_SURFACE_CREATE_INFO_EXT};
        auto create_headless = reinterpret_cast<PFN_vkCreateHeadlessSurfaceEXT>(
            vkGetInstanceProcAddr(instance,"vkCreateHeadlessSurfaceEXT"));
        if (!create_headless) throw std::runtime_error("vkCreateHeadlessSurfaceEXT unavailable");
        check(create_headless(instance,&surface_ci,nullptr,&surface),"vkCreateHeadlessSurfaceEXT");
#endif
    }

    void choose_device() {
        const auto devices = enumerate<VkPhysicalDevice>([&](uint32_t* n,VkPhysicalDevice* x) {
            return vkEnumeratePhysicalDevices(instance,n,x);
        },"vkEnumeratePhysicalDevices");
        int best_score = -1;
        for (const auto candidate : devices) {
            const auto extensions = enumerate<VkExtensionProperties>(
                [candidate](uint32_t* n,VkExtensionProperties* x) {
                    return vkEnumerateDeviceExtensionProperties(candidate,nullptr,n,x);
                },"vkEnumerateDeviceExtensionProperties");
            if (!has_extension(extensions,VK_KHR_SWAPCHAIN_EXTENSION_NAME)) continue;
            uint32_t num_families = 0;
            vkGetPhysicalDeviceQueueFamilyProperties(candidate,&num_families,nullptr);
            if (!num_families || num_families > 65536) continue;
            std::vector<VkQueueFamilyProperties> families(num_families);
            vkGetPhysicalDeviceQueueFamilyProperties(candidate,&num_families,families.data());
            if (num_families > families.size()) continue;
            uint32_t gf = kMissingQueue,pf = kMissingQueue;
            for (uint32_t i = 0; i < num_families; ++i) {
                if (families[i].queueCount == 0) continue;
                VkBool32 supports_present = VK_FALSE;
                check(vkGetPhysicalDeviceSurfaceSupportKHR(candidate,i,surface,&supports_present),
                      "vkGetPhysicalDeviceSurfaceSupportKHR");
                const bool supports_graphics = (families[i].queueFlags & VK_QUEUE_GRAPHICS_BIT) != 0;
                if (supports_graphics && supports_present) { gf = pf = i; break; }
                if (supports_graphics && gf == kMissingQueue) gf = i;
                if (supports_present && pf == kMissingQueue) pf = i;
            }
            if (gf == kMissingQueue || pf == kMissingQueue) continue;
            auto formats = enumerate<VkSurfaceFormatKHR>([&](uint32_t* n,VkSurfaceFormatKHR* x) {
                return vkGetPhysicalDeviceSurfaceFormatsKHR(candidate,surface,n,x);
            },"vkGetPhysicalDeviceSurfaceFormatsKHR");
            auto modes = enumerate<VkPresentModeKHR>([&](uint32_t* n,VkPresentModeKHR* x) {
                return vkGetPhysicalDeviceSurfacePresentModesKHR(candidate,surface,n,x);
            },"vkGetPhysicalDeviceSurfacePresentModesKHR");
            if (formats.empty() || modes.empty()) continue;
            VkPhysicalDeviceProperties props{};
            vkGetPhysicalDeviceProperties(candidate,&props);
            // Prefer a combined queue. Do not select a software CPU Vulkan
            // device as a substitute for native Android GPU execution.
#ifndef SKY_RENDER_TEST_HEADLESS
            if (props.deviceType == VK_PHYSICAL_DEVICE_TYPE_CPU) continue;
#endif
            const int score = (gf == pf ? 20 : 0) +
                (props.deviceType == VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU ? 10 :
                 props.deviceType == VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU ? 8 : 0);
            if (score > best_score) {
                best_score = score;
                physical = candidate;
                graphics_family = gf;
                present_family = pf;
            }
        }
        if (!physical) throw std::runtime_error("no native Vulkan GPU with graphics/present support");
        vkGetPhysicalDeviceMemoryProperties(physical,&memory_properties);
        VkPhysicalDeviceProperties props{};
        vkGetPhysicalDeviceProperties(physical,&props);
        device_max_texture_dimension = props.limits.maxImageDimension2D;
    }

    void create_device() {
        const float priority = 1.0f;
        std::array<VkDeviceQueueCreateInfo,2> queues{};
        queues[0].sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO;
        queues[0].queueFamilyIndex = graphics_family;
        queues[0].queueCount = 1;
        queues[0].pQueuePriorities = &priority;
        queues[1] = queues[0];
        queues[1].queueFamilyIndex = present_family;
        const char* extension = VK_KHR_SWAPCHAIN_EXTENSION_NAME;
        VkDeviceCreateInfo ci{VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO};
        ci.queueCreateInfoCount = graphics_family == present_family ? 1u : 2u;
        ci.pQueueCreateInfos = queues.data();
        ci.enabledExtensionCount = 1;
        ci.ppEnabledExtensionNames = &extension;
        check(vkCreateDevice(physical,&ci,nullptr,&device),"vkCreateDevice");
        vkGetDeviceQueue(device,graphics_family,0,&graphics);
        vkGetDeviceQueue(device,present_family,0,&present);

        VkCommandPoolCreateInfo pool_ci{VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
        pool_ci.flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
        pool_ci.queueFamilyIndex = graphics_family;
        check(vkCreateCommandPool(device,&pool_ci,nullptr,&command_pool),"vkCreateCommandPool");
        VkCommandBufferAllocateInfo alloc{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
        alloc.commandPool = command_pool;
        alloc.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
        alloc.commandBufferCount = 1;
        check(vkAllocateCommandBuffers(device,&alloc,&command),"vkAllocateCommandBuffers");
        VkFenceCreateInfo fence_ci{VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
        fence_ci.flags = VK_FENCE_CREATE_SIGNALED_BIT;
        check(vkCreateFence(device,&fence_ci,nullptr,&fence),"vkCreateFence");
        VkSemaphoreCreateInfo sem_ci{VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
        check(vkCreateSemaphore(device,&sem_ci,nullptr,&acquired),"vkCreateSemaphore(acquire)");
    }

    VkSampler make_sampler(VkFilter filter) {
        VkSamplerCreateInfo ci{VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO};
        ci.magFilter = filter;
        ci.minFilter = filter;
        ci.mipmapMode = filter == VK_FILTER_LINEAR ? VK_SAMPLER_MIPMAP_MODE_LINEAR
                                                   : VK_SAMPLER_MIPMAP_MODE_NEAREST;
        ci.addressModeU = VK_SAMPLER_ADDRESS_MODE_REPEAT;
        ci.addressModeV = VK_SAMPLER_ADDRESS_MODE_REPEAT;
        ci.addressModeW = VK_SAMPLER_ADDRESS_MODE_REPEAT;
        ci.maxLod = 16.0f; // actual image view limits sampling to generated levels
        VkSampler sampler = VK_NULL_HANDLE;
        check(vkCreateSampler(device,&ci,nullptr,&sampler),"vkCreateSampler");
        return sampler;
    }

    void create_texture_system() {
        VkDescriptorSetLayoutBinding binding{};
        binding.binding = 0;
        binding.descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
        binding.descriptorCount = 1;
        binding.stageFlags = VK_SHADER_STAGE_FRAGMENT_BIT;
        VkDescriptorSetLayoutCreateInfo layout{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO};
        layout.bindingCount = 1;
        layout.pBindings = &binding;
        check(vkCreateDescriptorSetLayout(device,&layout,nullptr,&texture_layout),"vkCreateDescriptorSetLayout");
        const uint32_t slots = static_cast<uint32_t>(kMaxTextures + 1);
        VkDescriptorPoolSize pool_size{VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,slots};
        VkDescriptorPoolCreateInfo pool{VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO};
        pool.flags = VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT;
        pool.maxSets = slots;
        pool.poolSizeCount = 1;
        pool.pPoolSizes = &pool_size;
        check(vkCreateDescriptorPool(device,&pool,nullptr,&texture_pool),"vkCreateDescriptorPool");
        linear_sampler = make_sampler(VK_FILTER_LINEAR);
        nearest_sampler = make_sampler(VK_FILTER_NEAREST);
    }

    VkImageView make_image_view(VkImage image,VkFormat format,VkImageAspectFlags aspect,uint32_t levels=1) {
        VkImageViewCreateInfo ci{VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};
        ci.image = image;
        ci.viewType = VK_IMAGE_VIEW_TYPE_2D;
        ci.format = format;
        ci.subresourceRange.aspectMask = aspect;
        ci.subresourceRange.levelCount = levels;
        ci.subresourceRange.layerCount = 1;
        VkImageView result = VK_NULL_HANDLE;
        check(vkCreateImageView(device,&ci,nullptr,&result),"vkCreateImageView");
        return result;
    }

    void create_texture(GpuTexture& target,const TextureImage& source) {
        if (source.width > device_max_texture_dimension || source.height > device_max_texture_dimension)
            throw std::runtime_error("texture dimension exceeds Vulkan device limit");
        const VkFormat format = source.srgb ? VK_FORMAT_R8G8B8A8_SRGB : VK_FORMAT_R8G8B8A8_UNORM;
        VkFormatProperties format_props{};
        vkGetPhysicalDeviceFormatProperties(physical,format,&format_props);
        if (!(format_props.optimalTilingFeatures & VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT))
            throw std::runtime_error("device cannot sample RGBA8 texture format");
        VkImageCreateInfo ci{VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO};
        ci.imageType = VK_IMAGE_TYPE_2D;
        ci.format = format;
        ci.extent = {source.width,source.height,1};
        target.levels = mip_layout(source.width,source.height);
        ci.mipLevels = static_cast<uint32_t>(target.levels.size());
        ci.arrayLayers = 1;
        ci.samples = VK_SAMPLE_COUNT_1_BIT;
        ci.tiling = VK_IMAGE_TILING_OPTIMAL;
        ci.usage = VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_SAMPLED_BIT;
        ci.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
        ci.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
        try {
            check(vkCreateImage(device,&ci,nullptr,&target.image),"vkCreateImage(texture)");
            VkMemoryRequirements req{};
            vkGetImageMemoryRequirements(device,target.image,&req);
            VkMemoryAllocateInfo alloc{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
            alloc.allocationSize = req.size;
            alloc.memoryTypeIndex = memory_type(req.memoryTypeBits,0,VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
            check(vkAllocateMemory(device,&alloc,nullptr,&target.memory),"vkAllocateMemory(texture)");
            check(vkBindImageMemory(device,target.image,target.memory,0),"vkBindImageMemory(texture)");
            target.view = make_image_view(target.image,format,VK_IMAGE_ASPECT_COLOR_BIT,ci.mipLevels);
            VkDescriptorSetAllocateInfo set_info{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO};
            set_info.descriptorPool = texture_pool;
            set_info.descriptorSetCount = 1;
            set_info.pSetLayouts = &texture_layout;
            check(vkAllocateDescriptorSets(device,&set_info,&target.descriptor),"vkAllocateDescriptorSets(texture)");
            VkDescriptorImageInfo image_info{};
            image_info.sampler = (format_props.optimalTilingFeatures &
                                  VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT)
                                  ? linear_sampler : nearest_sampler;
            image_info.imageView = target.view;
            image_info.imageLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
            VkWriteDescriptorSet write{VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET};
            write.dstSet = target.descriptor;
            write.dstBinding = 0;
            write.descriptorCount = 1;
            write.descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
            write.pImageInfo = &image_info;
            vkUpdateDescriptorSets(device,1,&write,0,nullptr);
            target.original = source;
        } catch (...) {
            destroy_texture(target);
            throw;
        }
    }

    void create_depth() {
        for (VkFormat f : {VK_FORMAT_D32_SFLOAT, VK_FORMAT_D24_UNORM_S8_UINT,
                           VK_FORMAT_D16_UNORM, VK_FORMAT_D32_SFLOAT_S8_UINT}) {
            VkFormatProperties properties{};
            vkGetPhysicalDeviceFormatProperties(physical,f,&properties);
            if (properties.optimalTilingFeatures & VK_FORMAT_FEATURE_DEPTH_STENCIL_ATTACHMENT_BIT) {
                depth_format = f;
                break;
            }
        }
        if (depth_format == VK_FORMAT_UNDEFINED)
            throw std::runtime_error("GPU has no supported depth attachment format");
        VkImageCreateInfo ci{VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO};
        ci.imageType = VK_IMAGE_TYPE_2D;
        ci.format = depth_format;
        ci.extent = {extent.width,extent.height,1};
        ci.mipLevels = 1;
        ci.arrayLayers = 1;
        ci.samples = VK_SAMPLE_COUNT_1_BIT;
        ci.tiling = VK_IMAGE_TILING_OPTIMAL;
        ci.usage = VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT;
        ci.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
        ci.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
        check(vkCreateImage(device,&ci,nullptr,&depth),"vkCreateImage(depth)");
        VkMemoryRequirements requirements{};
        vkGetImageMemoryRequirements(device,depth,&requirements);
        VkMemoryAllocateInfo alloc{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
        alloc.allocationSize = requirements.size;
        alloc.memoryTypeIndex = memory_type(requirements.memoryTypeBits,0,VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
        check(vkAllocateMemory(device,&alloc,nullptr,&depth_memory),"vkAllocateMemory(depth)");
        check(vkBindImageMemory(device,depth,depth_memory,0),"vkBindImageMemory(depth)");
        VkImageAspectFlags aspect = VK_IMAGE_ASPECT_DEPTH_BIT;
        if (has_stencil(depth_format)) aspect |= VK_IMAGE_ASPECT_STENCIL_BIT;
        depth_view = make_image_view(depth,depth_format,aspect);
    }

    void create_render_pass() {
        std::array<VkAttachmentDescription,2> attachments{};
        auto& color = attachments[0];
        color.format = color_format;
        color.samples = VK_SAMPLE_COUNT_1_BIT;
        color.loadOp = VK_ATTACHMENT_LOAD_OP_CLEAR;
        color.storeOp = VK_ATTACHMENT_STORE_OP_STORE;
        color.stencilLoadOp = VK_ATTACHMENT_LOAD_OP_DONT_CARE;
        color.stencilStoreOp = VK_ATTACHMENT_STORE_OP_DONT_CARE;
        color.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
#ifdef SKY_RENDER_TEST_HEADLESS
        color.finalLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
#else
        color.finalLayout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;
#endif
        auto& z = attachments[1];
        z.format = depth_format;
        z.samples = VK_SAMPLE_COUNT_1_BIT;
        z.loadOp = VK_ATTACHMENT_LOAD_OP_CLEAR;
        z.storeOp = VK_ATTACHMENT_STORE_OP_DONT_CARE;
        z.stencilLoadOp = VK_ATTACHMENT_LOAD_OP_DONT_CARE;
        z.stencilStoreOp = VK_ATTACHMENT_STORE_OP_DONT_CARE;
        z.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
        z.finalLayout = VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL;
        VkAttachmentReference color_ref{0,VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL};
        VkAttachmentReference depth_ref{1,VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL};
        VkSubpassDescription subpass{};
        subpass.pipelineBindPoint = VK_PIPELINE_BIND_POINT_GRAPHICS;
        subpass.colorAttachmentCount = 1;
        subpass.pColorAttachments = &color_ref;
        subpass.pDepthStencilAttachment = &depth_ref;
        VkSubpassDependency dependency{};
        dependency.srcSubpass = VK_SUBPASS_EXTERNAL;
        dependency.dstSubpass = 0;
        dependency.srcStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT |
                                  VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT |
                                  VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT;
        dependency.dstStageMask = dependency.srcStageMask;
        dependency.srcAccessMask = 0;
        dependency.dstAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT |
                                   VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT;
        dependency.dependencyFlags = VK_DEPENDENCY_BY_REGION_BIT;
        VkRenderPassCreateInfo ci{VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO};
        ci.attachmentCount = static_cast<uint32_t>(attachments.size());
        ci.pAttachments = attachments.data();
        ci.subpassCount = 1;
        ci.pSubpasses = &subpass;
#ifdef SKY_RENDER_TEST_HEADLESS
        std::array<VkSubpassDependency,2> dependencies{dependency,{}};
        dependencies[1].srcSubpass = 0;
        dependencies[1].dstSubpass = VK_SUBPASS_EXTERNAL;
        dependencies[1].srcStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
        dependencies[1].srcAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;
        dependencies[1].dstStageMask = VK_PIPELINE_STAGE_TRANSFER_BIT;
        dependencies[1].dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
        ci.dependencyCount = static_cast<uint32_t>(dependencies.size());
        ci.pDependencies = dependencies.data();
#else
        ci.dependencyCount = 1;
        ci.pDependencies = &dependency;
#endif
        check(vkCreateRenderPass(device,&ci,nullptr,&render_pass),"vkCreateRenderPass");
    }

    VkShaderModule shader(const uint32_t* words,std::size_t size) {
        VkShaderModuleCreateInfo ci{VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO};
        ci.codeSize = size;
        ci.pCode = words;
        VkShaderModule result = VK_NULL_HANDLE;
        check(vkCreateShaderModule(device,&ci,nullptr,&result),"vkCreateShaderModule");
        return result;
    }

    void create_pipeline() {
        VkShaderModule vs = VK_NULL_HANDLE, fs = VK_NULL_HANDLE;
        try {
            vs = shader(shaders::kMeshVertex,sizeof(shaders::kMeshVertex));
            fs = shader(shaders::kMeshFragment,sizeof(shaders::kMeshFragment));
            std::array<VkPipelineShaderStageCreateInfo,2> stages{};
            stages[0].sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
            stages[0].stage = VK_SHADER_STAGE_VERTEX_BIT;
            stages[0].module = vs;
            stages[0].pName = "main";
            stages[1] = stages[0];
            stages[1].stage = VK_SHADER_STAGE_FRAGMENT_BIT;
            stages[1].module = fs;
            const VkVertexInputBindingDescription binding{0,sizeof(Vertex),VK_VERTEX_INPUT_RATE_VERTEX};
            const std::array attributes{
                VkVertexInputAttributeDescription{0,0,VK_FORMAT_R32G32B32_SFLOAT,offsetof(Vertex,position)},
                VkVertexInputAttributeDescription{1,0,VK_FORMAT_R32G32B32_SFLOAT,offsetof(Vertex,color)},
                VkVertexInputAttributeDescription{2,0,VK_FORMAT_R32G32B32_SFLOAT,offsetof(Vertex,normal)},
                VkVertexInputAttributeDescription{3,0,VK_FORMAT_R32G32_SFLOAT,offsetof(Vertex,uv)}
            };
            VkPipelineVertexInputStateCreateInfo vertex_input{VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO};
            vertex_input.vertexBindingDescriptionCount = 1;
            vertex_input.pVertexBindingDescriptions = &binding;
            vertex_input.vertexAttributeDescriptionCount = static_cast<uint32_t>(attributes.size());
            vertex_input.pVertexAttributeDescriptions = attributes.data();

            VkPipelineInputAssemblyStateCreateInfo input_assembly{VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO};
            input_assembly.topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;
            VkPipelineViewportStateCreateInfo viewport{VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO};
            viewport.viewportCount = 1;
            viewport.scissorCount = 1;
            VkPipelineRasterizationStateCreateInfo raster{VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO};
            raster.polygonMode = VK_POLYGON_MODE_FILL;
            raster.cullMode = VK_CULL_MODE_NONE;
            raster.frontFace = VK_FRONT_FACE_COUNTER_CLOCKWISE;
            raster.lineWidth = 1;
            VkPipelineMultisampleStateCreateInfo ms{VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO};
            ms.rasterizationSamples = VK_SAMPLE_COUNT_1_BIT;
            VkPipelineDepthStencilStateCreateInfo depth_state{VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO};
            depth_state.depthTestEnable = VK_TRUE;
            depth_state.depthWriteEnable = VK_TRUE;
            depth_state.depthCompareOp = VK_COMPARE_OP_LESS;
            VkPipelineColorBlendAttachmentState color_attachment{};
            color_attachment.colorWriteMask = VK_COLOR_COMPONENT_R_BIT | VK_COLOR_COMPONENT_G_BIT |
                                              VK_COLOR_COMPONENT_B_BIT | VK_COLOR_COMPONENT_A_BIT;
            VkPipelineColorBlendStateCreateInfo blend{VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO};
            blend.attachmentCount = 1;
            blend.pAttachments = &color_attachment;
            const std::array dynamic_states{VK_DYNAMIC_STATE_VIEWPORT,VK_DYNAMIC_STATE_SCISSOR};
            VkPipelineDynamicStateCreateInfo dynamic{VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO};
            dynamic.dynamicStateCount = static_cast<uint32_t>(dynamic_states.size());
            dynamic.pDynamicStates = dynamic_states.data();
            VkPushConstantRange constants{VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT,0,sizeof(DrawConstants)};
            VkPipelineLayoutCreateInfo layout{VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};
            layout.setLayoutCount = 1;
            layout.pSetLayouts = &texture_layout;
            layout.pushConstantRangeCount = 1;
            layout.pPushConstantRanges = &constants;
            check(vkCreatePipelineLayout(device,&layout,nullptr,&pipeline_layout),"vkCreatePipelineLayout");
            VkGraphicsPipelineCreateInfo ci{VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO};
            ci.stageCount = static_cast<uint32_t>(stages.size());
            ci.pStages = stages.data();
            ci.pVertexInputState = &vertex_input;
            ci.pInputAssemblyState = &input_assembly;
            ci.pViewportState = &viewport;
            ci.pRasterizationState = &raster;
            ci.pMultisampleState = &ms;
            ci.pDepthStencilState = &depth_state;
            ci.pColorBlendState = &blend;
            ci.pDynamicState = &dynamic;
            ci.layout = pipeline_layout;
            ci.renderPass = render_pass;
            ci.subpass = 0;
            check(vkCreateGraphicsPipelines(device,VK_NULL_HANDLE,1,&ci,nullptr,&pipeline),"vkCreateGraphicsPipelines");
        } catch (...) {
            if (fs) vkDestroyShaderModule(device,fs,nullptr);
            if (vs) vkDestroyShaderModule(device,vs,nullptr);
            throw;
        }
        vkDestroyShaderModule(device,fs,nullptr);
        vkDestroyShaderModule(device,vs,nullptr);
    }

    // Returns false if the surface is temporarily undrawable.
    bool recreate_swapchain() {
        // Wait for previous submissions before reusing shared resources or
        // destroying old image views/framebuffers. Recheck native extent first.
        VkSurfaceCapabilitiesKHR caps{};
        check(vkGetPhysicalDeviceSurfaceCapabilitiesKHR(physical,surface,&caps),
              "vkGetPhysicalDeviceSurfaceCapabilitiesKHR");
        if (!(caps.supportedUsageFlags & VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT))
            throw std::runtime_error("surface lacks color attachment support");
        VkExtent2D requested = caps.currentExtent;
        if (!caps.maxImageExtent.width || !caps.maxImageExtent.height) return false;
        if (requested.width == std::numeric_limits<uint32_t>::max()) {
            const int32_t w = window_width(window);
            const int32_t h = window_height(window);
            if (w <= 0 || h <= 0) return false;
            requested.width = std::clamp(static_cast<uint32_t>(w),caps.minImageExtent.width,caps.maxImageExtent.width);
            requested.height = std::clamp(static_cast<uint32_t>(h),caps.minImageExtent.height,caps.maxImageExtent.height);
        }
        if (!requested.width || !requested.height) return false;
        const auto min=SurfaceExtent{caps.minImageExtent.width,caps.minImageExtent.height};
        const auto max=SurfaceExtent{caps.maxImageExtent.width,caps.maxImageExtent.height};
        auto current=static_cast<SurfaceTransform>(caps.currentTransform);
        auto supported=static_cast<uint32_t>(caps.supportedTransforms);
#ifdef SKY_RENDER_TEST_HEADLESS
        // The real headless WSI is identity. Override only our render layout
        // so CI exercises the same physical extent and matrix for all rotations.
        current=window->simulate_pretransform;
        supported|=static_cast<uint32_t>(current);
#endif
        const auto layout=choose_surface_layout({requested.width,requested.height},min,max,current,supported);
        // Do not request dozens of surfaces or exceed device limits on malformed
        // state. Standard phone GPUs typically expose 2-4 swapchain images.
        if (caps.minImageCount > 64) throw std::runtime_error("surface requires too many swapchain images");
        uint32_t image_count = caps.minImageCount + 1;
        if (caps.maxImageCount) image_count = std::min(image_count,caps.maxImageCount);
        if (image_count < caps.minImageCount) throw std::runtime_error("invalid surface image-count capabilities");
        const auto formats = enumerate<VkSurfaceFormatKHR>([&](uint32_t* n,VkSurfaceFormatKHR* x) {
            return vkGetPhysicalDeviceSurfaceFormatsKHR(physical,surface,n,x);
        },"vkGetPhysicalDeviceSurfaceFormatsKHR");
        const auto selected = surface_format(formats);
        VkCompositeAlphaFlagBitsKHR alpha = VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;
        bool alpha_found = false;
        for (auto a : {VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR,VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT_KHR,
                       VK_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT_KHR,VK_COMPOSITE_ALPHA_INHERIT_BIT_KHR}) {
            if (caps.supportedCompositeAlpha & a) {alpha=a; alpha_found=true; break;}
        }
        if (!alpha_found) throw std::runtime_error("surface lacks composite alpha mode");
        check(vkDeviceWaitIdle(device),"vkDeviceWaitIdle(recreate)");
        destroy_swapchain();
        surface_layout = layout;
        extent = {layout.image.width,layout.image.height};
        color_format = selected.format;
        const std::array families{graphics_family,present_family};
        VkSwapchainCreateInfoKHR ci{VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR};
        ci.surface = surface;
        ci.minImageCount = image_count;
        ci.imageFormat = selected.format;
        ci.imageColorSpace = selected.colorSpace;
        ci.imageExtent = extent;
        ci.imageArrayLayers = 1;
        ci.imageUsage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
#ifdef SKY_RENDER_TEST_HEADLESS
        if (!(caps.supportedUsageFlags & VK_IMAGE_USAGE_TRANSFER_SRC_BIT))
            throw std::runtime_error("headless surface lacks readback transfer-src support");
        ci.imageUsage |= VK_IMAGE_USAGE_TRANSFER_SRC_BIT;
#endif
        ci.imageSharingMode = graphics_family == present_family ? VK_SHARING_MODE_EXCLUSIVE : VK_SHARING_MODE_CONCURRENT;
        if (graphics_family != present_family) {
            ci.queueFamilyIndexCount = static_cast<uint32_t>(families.size());
            ci.pQueueFamilyIndices = families.data();
        }
#ifdef SKY_RENDER_TEST_HEADLESS
        ci.preTransform = caps.currentTransform; // never advertise simulated transform to real WSI
#else
        ci.preTransform = static_cast<VkSurfaceTransformFlagBitsKHR>(layout.pre);
#endif
        ci.compositeAlpha = alpha;
        ci.presentMode = VK_PRESENT_MODE_FIFO_KHR;
        ci.clipped = VK_TRUE;
        const VkResult created = vkCreateSwapchainKHR(device,&ci,nullptr,&swapchain);
        if (created == VK_ERROR_OUT_OF_DATE_KHR) {
            // Window changed between capabilities query and creation.
            extent = {};
            surface_layout = {};
            return false;
        }
        check(created,"vkCreateSwapchainKHR");
        const auto handles = enumerate<VkImage>([&](uint32_t* n,VkImage* x) {
            return vkGetSwapchainImagesKHR(device,swapchain,n,x);
        },"vkGetSwapchainImagesKHR");
        if (handles.empty() || handles.size() > 64)
            throw std::runtime_error("invalid swapchain image inventory");
        images.resize(handles.size());
        create_depth();
        create_render_pass();
        create_pipeline();
        VkSemaphoreCreateInfo sem_ci{VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
        for (std::size_t i = 0; i < images.size(); ++i) {
            auto& target = images[i];
            target.image = handles[i];
            target.view = make_image_view(target.image,color_format,VK_IMAGE_ASPECT_COLOR_BIT);
            const std::array attachments{target.view,depth_view};
            VkFramebufferCreateInfo fb_ci{VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO};
            fb_ci.renderPass = render_pass;
            fb_ci.attachmentCount = static_cast<uint32_t>(attachments.size());
            fb_ci.pAttachments = attachments.data();
            fb_ci.width = extent.width;
            fb_ci.height = extent.height;
            fb_ci.layers = 1;
            check(vkCreateFramebuffer(device,&fb_ci,nullptr,&target.framebuffer),"vkCreateFramebuffer");
            check(vkCreateSemaphore(device,&sem_ci,nullptr,&target.finished),"vkCreateSemaphore(present)");
        }
        rebuild = false;
        return true;
    }

    void ensure_buffer(Buffer& buffer,VkBufferUsageFlags usage,VkDeviceSize size,bool geometric = true) {
        if (buffer.capacity < size) {
            // Geometric growth reduces reallocations under cell-streaming churn;
            // one-time texture staging is instead page-rounded to avoid
            // doubling a 64 MiB image set. Scene validation bounds all sizes.
            VkDeviceSize capacity = 4096;
            if (geometric) {
                while (capacity < size) capacity *= 2;
            } else {
                capacity = (size + 4095) & ~VkDeviceSize(4095);
            }
            Buffer next{};
            try {
                VkBufferCreateInfo ci{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
                ci.size = capacity;
                ci.usage = usage;
                ci.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
                check(vkCreateBuffer(device,&ci,nullptr,&next.buffer),"vkCreateBuffer(mesh)");
                VkMemoryRequirements req{};
                vkGetBufferMemoryRequirements(device,next.buffer,&req);
                VkMemoryAllocateInfo alloc{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
                alloc.allocationSize = req.size;
                alloc.memoryTypeIndex = memory_type(req.memoryTypeBits,VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT,
                                                    VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
                next.coherent = (memory_properties.memoryTypes[alloc.memoryTypeIndex].propertyFlags &
                                 VK_MEMORY_PROPERTY_HOST_COHERENT_BIT) != 0;
                check(vkAllocateMemory(device,&alloc,nullptr,&next.memory),"vkAllocateMemory(mesh)");
                check(vkBindBufferMemory(device,next.buffer,next.memory,0),"vkBindBufferMemory(mesh)");
                check(vkMapMemory(device,next.memory,0,VK_WHOLE_SIZE,0,&next.mapped),"vkMapMemory(mesh)");
                next.capacity = capacity;
            } catch (...) {
                destroy_buffer(next);
                throw;
            }
            destroy_buffer(buffer);
            buffer = next;
        }
    }

    void upload(Buffer& buffer,VkBufferUsageFlags usage,const void* data,VkDeviceSize size) {
        if (!size) return;
        ensure_buffer(buffer,usage,size);
        std::memcpy(buffer.mapped,data,static_cast<std::size_t>(size));
        if (!buffer.coherent) {
            // Entire allocation includes the last non-coherent atom.
            VkMappedMemoryRange range{VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE};
            range.memory = buffer.memory;
            range.offset = 0;
            range.size = VK_WHOLE_SIZE;
            check(vkFlushMappedMemoryRanges(device,1,&range),"vkFlushMappedMemoryRanges(mesh)");
        }
    }

    void sync_textures(const SceneFrame& frame) {
        // Called only after graphics fence has signaled. Image resources are
        // not used by the presentation engine; their descriptor/image
        // lifetimes are therefore completely ordered by that graphics fence.
        if (textures.size() > frame.textures.size()) {
            for (std::size_t i = frame.textures.size(); i < textures.size(); ++i)
                destroy_texture(textures[i]);
        }
        textures.resize(frame.textures.size());
        struct Pending { GpuTexture* texture; VkDeviceSize offset; };
        std::vector<Pending> pending;
        VkDeviceSize total = 0;
        auto enqueue = [&](GpuTexture& target,const TextureImage& source) {
            if (target.image && target.original.width == source.width &&
                target.original.height == source.height && target.original.srgb == source.srgb &&
                target.original.rgba8 == source.rgba8) return;
            destroy_texture(target);
            create_texture(target,source);
            pending.push_back({&target,total});
            const auto& last=target.levels.back();
            total += last.offset+last.size; // all mip levels, 4-byte alignment
        };
        if (!white.image) {
            const TextureImage fallback{1,1,{255,255,255,255},false};
            enqueue(white,fallback);
        }
        for (std::size_t i = 0; i < frame.textures.size(); ++i)
            enqueue(textures[i],frame.textures[i]);
        if (pending.empty()) return;

        ensure_buffer(texture_staging,VK_BUFFER_USAGE_TRANSFER_SRC_BIT,total,false);
        auto* mapped = static_cast<std::uint8_t*>(texture_staging.mapped);
        for (const auto& upload : pending) {
            const auto& original=upload.texture->original;
            std::memcpy(mapped+upload.offset,original.rgba8.data(),original.rgba8.size());
            const auto tail=make_mip_tail(original,upload.texture->levels);
            if (!tail.empty()) std::memcpy(mapped+upload.offset+original.rgba8.size(),tail.data(),tail.size());
        }
        if (!texture_staging.coherent) {
            VkMappedMemoryRange range{VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE};
            range.memory = texture_staging.memory;
            range.size = VK_WHOLE_SIZE;
            check(vkFlushMappedMemoryRanges(device,1,&range),"vkFlushMappedMemoryRanges(texture staging)");
        }

        // One explicit upload command + fence for the entire changed set.
        // Transfer availability and shader-read visibility are recorded before
        // any graphics sampling. No runtime resource loading on a GPU thread.
        check(vkResetCommandBuffer(command,0),"vkResetCommandBuffer(texture upload)");
        VkCommandBufferBeginInfo begin{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
        begin.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
        check(vkBeginCommandBuffer(command,&begin),"vkBeginCommandBuffer(texture upload)");
        for (const auto& upload : pending) {
            auto* target = upload.texture;
            VkImageMemoryBarrier barrier{VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER};
            barrier.srcAccessMask = 0;
            barrier.dstAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
            barrier.oldLayout = VK_IMAGE_LAYOUT_UNDEFINED;
            barrier.newLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
            barrier.srcQueueFamilyIndex = barrier.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
            barrier.image = target->image;
            barrier.subresourceRange.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
            barrier.subresourceRange.levelCount = static_cast<uint32_t>(target->levels.size());
            barrier.subresourceRange.layerCount = 1;
            vkCmdPipelineBarrier(command,VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT,
                                 0,0,nullptr,0,nullptr,1,&barrier);
            std::vector<VkBufferImageCopy> copies;
            copies.reserve(target->levels.size());
            for (uint32_t level=0;level<target->levels.size();++level) {
                const auto& info=target->levels[level];
                VkBufferImageCopy copy{};
                copy.bufferOffset = upload.offset+info.offset;
                copy.imageSubresource.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
                copy.imageSubresource.mipLevel = level;
                copy.imageSubresource.layerCount = 1;
                copy.imageExtent = {info.width,info.height,1};
                copies.push_back(copy);
            }
            vkCmdCopyBufferToImage(command,texture_staging.buffer,target->image,
                                   VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                                   static_cast<uint32_t>(copies.size()),copies.data());
            barrier.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
            barrier.dstAccessMask = VK_ACCESS_SHADER_READ_BIT;
            barrier.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
            barrier.newLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
            vkCmdPipelineBarrier(command,VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
                                 0,0,nullptr,0,nullptr,1,&barrier);
        }
        check(vkEndCommandBuffer(command),"vkEndCommandBuffer(texture upload)");
        VkSubmitInfo submit{VK_STRUCTURE_TYPE_SUBMIT_INFO};
        submit.commandBufferCount = 1;
        submit.pCommandBuffers = &command;
        check(vkResetFences(device,1,&fence),"vkResetFences(texture upload)");
        check(vkQueueSubmit(graphics,1,&submit,fence),"vkQueueSubmit(texture upload)");
        check(vkWaitForFences(device,1,&fence,VK_TRUE,UINT64_MAX),"vkWaitForFences(texture upload)");
#ifdef SKY_RENDER_TEST_HEADLESS
        test_stats.texture_image_uploads += pending.size();
        ++test_stats.texture_upload_submissions;
#endif
        destroy_buffer(texture_staging); // release transient CPU-visible upload memory
    }

    bool static_cache_match(const SceneFrame& frame,std::optional<uint64_t> revision) const noexcept {
        return revision && cached_revision == revision && cached_frame == &frame &&
               cached_vertices == frame.vertices.data() && cached_vertex_count == frame.vertices.size() &&
               cached_indices == frame.indices.data() && cached_index_count == frame.indices.size() &&
               cached_batches == frame.batches.data() && cached_batch_count == frame.batches.size() &&
               cached_textures == frame.textures.data() && cached_texture_count == frame.textures.size();
    }

    void remember_scene(const SceneFrame& frame,std::optional<uint64_t> revision) noexcept {
        cached_revision = revision;
        cached_frame = &frame;
        cached_vertices = frame.vertices.data();
        cached_vertex_count = frame.vertices.size();
        cached_indices = frame.indices.data();
        cached_index_count = frame.indices.size();
        cached_batches = frame.batches.data();
        cached_batch_count = frame.batches.size();
        cached_textures = frame.textures.data();
        cached_texture_count = frame.textures.size();
    }

    void record(const SceneFrame& frame,const DynamicMesh* dynamic_mesh,
                uint32_t image_index,const Matrix4& matrix) {
        check(vkResetCommandBuffer(command,0),"vkResetCommandBuffer");
        VkCommandBufferBeginInfo begin{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
        begin.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
        check(vkBeginCommandBuffer(command,&begin),"vkBeginCommandBuffer");
        std::array<VkClearValue,2> clear{};
        for (unsigned i=0;i<4;++i) clear[0].color.float32[i] = std::clamp(frame.clear[i],0.0f,1.0f);
        clear[1].depthStencil = {1.0f,0};
        VkRenderPassBeginInfo pass{VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO};
        pass.renderPass = render_pass;
        pass.framebuffer = images[image_index].framebuffer;
        pass.renderArea.extent = extent;
        pass.clearValueCount = static_cast<uint32_t>(clear.size());
        pass.pClearValues = clear.data();
        vkCmdBeginRenderPass(command,&pass,VK_SUBPASS_CONTENTS_INLINE);
        const bool has_dynamic = dynamic_mesh && !dynamic_mesh->vertices.empty();
        if (!frame.vertices.empty() || has_dynamic) {
            const VkViewport viewport{0,0,static_cast<float>(extent.width),static_cast<float>(extent.height),0,1};
            const VkRect2D scissor{{0,0},extent};
            vkCmdSetViewport(command,0,1,&viewport);
            vkCmdSetScissor(command,0,1,&scissor);
            vkCmdBindPipeline(command,VK_PIPELINE_BIND_POINT_GRAPHICS,pipeline);
            const DrawConstants constants{
                matrix,
                {frame.camera.position.x,frame.camera.position.y,frame.camera.position.z,
                 frame.terrain_lighting ? 1.0f : 0.0f},
                {clear[0].color.float32[0],clear[0].color.float32[1],clear[0].color.float32[2],0.0065f}
            };
            vkCmdPushConstants(command,pipeline_layout,VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT,
                               0,sizeof(constants),&constants);
            const VkDeviceSize offset = 0;
            VkDescriptorSet bound = VK_NULL_HANDLE;
            const auto bind_texture = [&](int32_t index) {
                VkDescriptorSet descriptor = index < 0 ? white.descriptor : textures[static_cast<std::size_t>(index)].descriptor;
                if (descriptor != bound) {
                    vkCmdBindDescriptorSets(command,VK_PIPELINE_BIND_POINT_GRAPHICS,pipeline_layout,
                                            0,1,&descriptor,0,nullptr);
                    bound = descriptor;
                }
            };
            if (!frame.vertices.empty()) {
                vkCmdBindVertexBuffers(command,0,1,&vertices.buffer,&offset);
                if (!frame.indices.empty()) {
                    vkCmdBindIndexBuffer(command,indices.buffer,0,VK_INDEX_TYPE_UINT32);
                    if (frame.batches.empty()) {
                        bind_texture(-1);
                        vkCmdDrawIndexed(command,static_cast<uint32_t>(frame.indices.size()),1,0,0,0);
                    } else {
                        for (const auto& batch : frame.batches) {
                            bind_texture(batch.texture_index);
                            vkCmdDrawIndexed(command,batch.index_count,1,batch.first_index,0,0);
                        }
                    }
                } else {
                    bind_texture(-1);
                    vkCmdDraw(command,static_cast<uint32_t>(frame.vertices.size()),1,0,0);
                }
            }
            // The actor uses its own buffers but the same attachment and
            // push constants: static terrain/structures occlude it normally.
            // Bind an opaque white texture independent of preceding batches.
            if (has_dynamic) {
                vkCmdBindVertexBuffers(command,0,1,&dynamic_vertices.buffer,&offset);
                bind_texture(-1);
                if (!dynamic_mesh->indices.empty()) {
                    vkCmdBindIndexBuffer(command,dynamic_indices.buffer,0,VK_INDEX_TYPE_UINT32);
                    vkCmdDrawIndexed(command,static_cast<uint32_t>(dynamic_mesh->indices.size()),1,0,0,0);
                } else {
                    vkCmdDraw(command,static_cast<uint32_t>(dynamic_mesh->vertices.size()),1,0,0);
                }
            }
        }
        vkCmdEndRenderPass(command);
#ifdef SKY_RENDER_TEST_HEADLESS
        // Test-only image readback: verify output of the real Vulkan
        // swapchain pipeline, then transition to PRESENT before presenting.
        VkBufferImageCopy copy{};
        copy.imageSubresource.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
        copy.imageSubresource.layerCount = 1;
        copy.imageExtent = {extent.width,extent.height,1};
        vkCmdCopyImageToBuffer(command,images[image_index].image,
                               VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,readback.buffer,1,&copy);
        VkBufferMemoryBarrier host_barrier{VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER};
        host_barrier.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
        host_barrier.dstAccessMask = VK_ACCESS_HOST_READ_BIT;
        host_barrier.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        host_barrier.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        host_barrier.buffer = readback.buffer;
        host_barrier.size = VK_WHOLE_SIZE;
        vkCmdPipelineBarrier(command,VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_HOST_BIT,
                             0,0,nullptr,1,&host_barrier,0,nullptr);
        VkImageMemoryBarrier present_barrier{VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER};
        present_barrier.srcAccessMask = VK_ACCESS_TRANSFER_READ_BIT;
        present_barrier.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
        present_barrier.newLayout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;
        present_barrier.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        present_barrier.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        present_barrier.image = images[image_index].image;
        present_barrier.subresourceRange.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
        present_barrier.subresourceRange.levelCount = 1;
        present_barrier.subresourceRange.layerCount = 1;
        vkCmdPipelineBarrier(command,VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,
                             0,0,nullptr,0,nullptr,1,&present_barrier);
#endif
        check(vkEndCommandBuffer(command),"vkEndCommandBuffer");
    }

    DrawResult render(const SceneFrame& frame,std::optional<uint64_t> revision,
                      const DynamicMesh* dynamic_mesh = nullptr) {
        if (!active) return surface_lost ? DrawResult::SurfaceLost : DrawResult::Fatal;
        const bool same_content = static_cache_match(frame,revision);
        if (same_content ? !validate_view(frame,&error) : !validate_scene(frame,&error))
            return DrawResult::InvalidFrame;
        if (dynamic_mesh && !validate_dynamic_mesh(*dynamic_mesh,&error))
            return DrawResult::InvalidFrame;
        if ((rebuild || !swapchain) && !recreate_swapchain()) return DrawResult::Retry;
        const VkResult waited = vkWaitForFences(device,1,&fence,VK_TRUE,kWaitNs);
        if (waited == VK_TIMEOUT) return DrawResult::Retry;
        check(waited,"vkWaitForFences");
        if (!same_content) {
            upload(vertices,VK_BUFFER_USAGE_VERTEX_BUFFER_BIT,frame.vertices.data(),
                   sizeof(Vertex)*frame.vertices.size());
            upload(indices,VK_BUFFER_USAGE_INDEX_BUFFER_BIT,frame.indices.data(),
                   sizeof(uint32_t)*frame.indices.size());
            sync_textures(frame);
            remember_scene(frame,revision);
#ifdef SKY_RENDER_TEST_HEADLESS
            ++test_stats.geometry_uploads;
#endif
        }
        // All previous graphics access has completed. Reuse geometrically
        // grown mapped buffer allocations; only the small posed mesh is
        // copied during camera/actor motion, never the static world buffers.
        if (dynamic_mesh && !dynamic_mesh->vertices.empty()) {
#ifdef SKY_RENDER_TEST_HEADLESS
            const auto prior_vertices_capacity = dynamic_vertices.capacity;
            const auto prior_indices_capacity = dynamic_indices.capacity;
#endif
            upload(dynamic_vertices,VK_BUFFER_USAGE_VERTEX_BUFFER_BIT,dynamic_mesh->vertices.data(),
                   sizeof(Vertex)*dynamic_mesh->vertices.size());
            upload(dynamic_indices,VK_BUFFER_USAGE_INDEX_BUFFER_BIT,dynamic_mesh->indices.data(),
                   sizeof(uint32_t)*dynamic_mesh->indices.size());
#ifdef SKY_RENDER_TEST_HEADLESS
            ++test_stats.dynamic_geometry_uploads;
            test_stats.dynamic_buffer_reallocations +=
                (dynamic_vertices.capacity != prior_vertices_capacity) +
                (dynamic_indices.capacity != prior_indices_capacity);
#endif
        }
#ifdef SKY_RENDER_TEST_HEADLESS
        if (extent.width > 4096 || extent.height > 4096)
            throw std::runtime_error("headless readback extent too large");
        ensure_buffer(readback,VK_BUFFER_USAGE_TRANSFER_DST_BIT,
                      VkDeviceSize(extent.width)*extent.height*4);
#endif
        const Matrix4 matrix = surface_camera_view_projection(frame.camera,surface_layout);
        uint32_t index = 0;
        const VkResult result = vkAcquireNextImageKHR(device,swapchain,kWaitNs,acquired,VK_NULL_HANDLE,&index);
        if (result == VK_TIMEOUT || result == VK_NOT_READY) return DrawResult::Retry;
        if (result == VK_ERROR_OUT_OF_DATE_KHR) { rebuild=true; return DrawResult::Retry; }
        if (result == VK_SUBOPTIMAL_KHR) rebuild = true;
        else check(result,"vkAcquireNextImageKHR");
        if (index >= images.size()) throw std::runtime_error("invalid acquired image index");
        record(frame,dynamic_mesh,index,matrix);
        // Reset only after successful acquisition and recording. Resetting
        // before OUT_OF_DATE/TIMEOUT would leave an unsignaled fence.
        check(vkResetFences(device,1,&fence),"vkResetFences");
        const VkPipelineStageFlags stage = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
        VkSubmitInfo submit{VK_STRUCTURE_TYPE_SUBMIT_INFO};
        submit.waitSemaphoreCount = 1;
        submit.pWaitSemaphores = &acquired;
        submit.pWaitDstStageMask = &stage;
        submit.commandBufferCount = 1;
        submit.pCommandBuffers = &command;
        submit.signalSemaphoreCount = 1;
        submit.pSignalSemaphores = &images[index].finished;
        check(vkQueueSubmit(graphics,1,&submit,fence),"vkQueueSubmit");
        VkPresentInfoKHR info{VK_STRUCTURE_TYPE_PRESENT_INFO_KHR};
        info.waitSemaphoreCount = 1;
        info.pWaitSemaphores = &images[index].finished;
        info.swapchainCount = 1;
        info.pSwapchains = &swapchain;
        info.pImageIndices = &index;
        const VkResult shown = vkQueuePresentKHR(present,&info);
        if (shown == VK_ERROR_OUT_OF_DATE_KHR) { rebuild = true; return DrawResult::Retry; }
        if (shown == VK_SUBOPTIMAL_KHR) rebuild = true;
        else check(shown,"vkQueuePresentKHR");
        return DrawResult::Presented;
    }
};

Renderer::Renderer() : impl_(std::make_unique<Impl>()) {}
Renderer::~Renderer() = default;

bool Renderer::initialize(void* native_window) {
    auto& p = *impl_;
    p.release();
    p.error.clear();
    if (!native_window) { p.error = "ANativeWindow is null"; return false; }
    p.window = static_cast<NativeWindow*>(native_window);
    acquire_window(p.window);
    try {
        p.create_instance();
        p.choose_device();
        p.create_device();
        p.create_texture_system();
        p.active = true;
        (void)p.recreate_swapchain(); // zero extent may defer creation until draw
        return true;
    } catch (const std::exception& e) {
        p.fail(e);
        p.release(); // preserves error
        return false;
    }
}

void Renderer::shutdown() noexcept { impl_->release(); }
void Renderer::notify_resize() noexcept { impl_->rebuild = true; }
DrawResult Renderer::draw(const SceneFrame& frame) {
    auto& p = *impl_;
    try {
        return p.render(frame,std::nullopt);
    } catch (const std::exception& e) {
        p.fail(e);
        return p.surface_lost ? DrawResult::SurfaceLost : DrawResult::Fatal;
    }
}
DrawResult Renderer::draw_cached(const SceneFrame& frame,std::uint64_t content_revision) {
    auto& p = *impl_;
    try {
        return p.render(frame,content_revision);
    } catch (const std::exception& e) {
        p.fail(e);
        return p.surface_lost ? DrawResult::SurfaceLost : DrawResult::Fatal;
    }
}
DrawResult Renderer::draw_cached(const SceneFrame& frame,std::uint64_t content_revision,
                                 const DynamicMesh& dynamic_mesh) {
    auto& p = *impl_;
    try {
        return p.render(frame,content_revision,&dynamic_mesh);
    } catch (const std::exception& e) {
        p.fail(e);
        return p.surface_lost ? DrawResult::SurfaceLost : DrawResult::Fatal;
    }
}
bool Renderer::ready() const noexcept { return impl_->active; }
std::string Renderer::last_error() const { return impl_->error; }
std::string Renderer::surface_diagnostics() const {
    const auto& layout=impl_->surface_layout;
    if(!layout.image.width || !layout.image.height) return "surface unavailable";
    return "logical "+std::to_string(layout.logical.width)+"x"+std::to_string(layout.logical.height)+
           "; image "+std::to_string(layout.image.width)+"x"+std::to_string(layout.image.height)+
           "; current="+std::to_string(static_cast<uint32_t>(layout.current))+
           "; pre="+std::to_string(static_cast<uint32_t>(layout.pre));
}

#ifdef SKY_RENDER_TEST_HEADLESS
HeadlessTestStats Renderer::test_stats() const noexcept { return impl_->test_stats; }
HeadlessTestImage Renderer::test_readback_rgba8() {
    auto& p = *impl_;
    if (!p.active || !p.readback.mapped || !p.extent.width || !p.extent.height)
        throw std::runtime_error("headless readback unavailable");
    check(vkWaitForFences(p.device,1,&p.fence,VK_TRUE,UINT64_MAX),"vkWaitForFences(readback)");
    if (!p.readback.coherent) {
        VkMappedMemoryRange range{VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE};
        range.memory = p.readback.memory;
        range.size = VK_WHOLE_SIZE;
        check(vkInvalidateMappedMemoryRanges(p.device,1,&range),"vkInvalidateMappedMemoryRanges");
    }
    const auto* src = static_cast<const uint8_t*>(p.readback.mapped);
    const auto count = static_cast<std::size_t>(p.extent.width)*p.extent.height*4;
    HeadlessTestImage result{p.extent.width,p.extent.height,
                             std::vector<uint8_t>(src,src+count)};
    if (p.color_format == VK_FORMAT_B8G8R8A8_UNORM || p.color_format == VK_FORMAT_B8G8R8A8_SRGB) {
        for (std::size_t i = 0; i < result.rgba8.size(); i += 4)
            std::swap(result.rgba8[i],result.rgba8[i+2]);
    } else if (p.color_format != VK_FORMAT_R8G8B8A8_UNORM && p.color_format != VK_FORMAT_R8G8B8A8_SRGB) {
        throw std::runtime_error("unsupported readback pixel format");
    }
    return result;
}
std::array<uint8_t,4> Renderer::test_readback_pixel(uint32_t x,uint32_t y) {
    auto& p = *impl_;
    if (!p.active || !p.readback.mapped || x >= p.extent.width || y >= p.extent.height)
        throw std::runtime_error("headless readback unavailable");
    check(vkWaitForFences(p.device,1,&p.fence,VK_TRUE,UINT64_MAX),"vkWaitForFences(readback)");
    if (!p.readback.coherent) {
        VkMappedMemoryRange range{VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE};
        range.memory = p.readback.memory;
        range.size = VK_WHOLE_SIZE;
        check(vkInvalidateMappedMemoryRanges(p.device,1,&range),"vkInvalidateMappedMemoryRanges");
    }
    const auto* src = static_cast<const uint8_t*>(p.readback.mapped)
        + (std::size_t(y)*p.extent.width+x)*4;
    if (p.color_format == VK_FORMAT_B8G8R8A8_UNORM || p.color_format == VK_FORMAT_B8G8R8A8_SRGB)
        return {src[2],src[1],src[0],src[3]};
    if (p.color_format != VK_FORMAT_R8G8B8A8_UNORM && p.color_format != VK_FORMAT_R8G8B8A8_SRGB)
        throw std::runtime_error("unsupported readback pixel format");
    return {src[0],src[1],src[2],src[3]};
}
#endif

} // namespace sky::render

#endif // Android or explicit host-only Vulkan test
