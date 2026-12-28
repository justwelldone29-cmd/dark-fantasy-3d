#pragma once

#include <array>
#include <cstddef>
#include <memory>
#include <string>
#include <sky/types.hpp>

namespace sky::render {

inline constexpr std::size_t kMaxVertices = 2'000'000;
inline constexpr std::size_t kMaxIndices = 6'000'000;
inline constexpr std::size_t kMaxTextures = 64;
inline constexpr std::uint32_t kMaxTextureDimension = 4096;
inline constexpr std::size_t kMaxTextureBytes = 64u * 1024u * 1024u;
// Full mip chains for 2D textures add about one third. This absolute
// total budget also bounds unusual narrow/odd-sized images.
inline constexpr std::size_t kMaxTextureMipBytes = kMaxTextureBytes + kMaxTextureBytes / 3 + 64;
inline constexpr std::size_t kMaxBatches = 65'536;
// Small, independently streamed CPU-posed meshes (M3 inspection proxy).
// This budget is separate from cached world geometry and texture data.
inline constexpr std::size_t kMaxDynamicVertices = 65'536;
inline constexpr std::size_t kMaxDynamicIndices = 196'608;
struct DynamicMesh {
    std::vector<Vertex> vertices;
    std::vector<std::uint32_t> indices;
};

// Camera yaw and pitch are in radians, positive yaw faces +X from -Z;
// positive pitch looks upward. World is right-handed Y-up.
// Matrix is column-major as expected by GLSL mat4, for Vulkan Z in [0,1]
// and a positive-height viewport (projection flips Y).
using Matrix4 = std::array<float, 16>;

// Matches VK_KHR_surface transform values without requiring Vulkan headers
// in the portable math tests. Rotations are clockwise on the screen.
enum class SurfaceTransform : std::uint32_t {
    Identity=1, Rotate90=2, Rotate180=4, Rotate270=8,
    Mirror=16, MirrorRotate90=32, MirrorRotate180=64, MirrorRotate270=128,
    Inherit=256
};
struct SurfaceExtent { std::uint32_t width=0, height=0; };
struct SurfaceLayout {
    SurfaceExtent logical, image;
    SurfaceTransform current=SurfaceTransform::Identity;
    SurfaceTransform pre=SurfaceTransform::Identity;
};
// Logical extent is the current upright window. A quarter-turn pretransform
// uses the natural image extent (axes exchanged); the camera aspect stays
// logical. If not supported, prefer compositor-handled IDENTITY.
SurfaceLayout choose_surface_layout(SurfaceExtent logical,SurfaceExtent minimum,SurfaceExtent maximum,
                                    SurfaceTransform current,std::uint32_t supported_transforms);
Matrix4 surface_camera_view_projection(const Camera&,const SurfaceLayout&,
                                      float near_plane=0.1f,float far_plane=2000.0f);

std::uint32_t texture_mip_levels(std::uint32_t width,std::uint32_t height) noexcept;
std::size_t texture_mip_bytes(std::uint32_t width,std::uint32_t height) noexcept;
bool validate_view(const SceneFrame& frame, std::string* reason = nullptr);
bool validate_scene(const SceneFrame& frame, std::string* reason = nullptr);
// Dynamic vertices are in engine world space, same opaque depth-tested
// pass as the static mesh. No indices means non-indexed triangles.
bool validate_dynamic_mesh(const DynamicMesh& mesh, std::string* reason = nullptr);
Matrix4 camera_view_projection(const Camera& camera, float aspect,
                               float near_plane = 0.1f, float far_plane = 2000.0f);

// Retry means no frame was presented (zero extent, transient acquire timeout,
// or swapchain rebuild); call draw again when the native window is drawable.
// SurfaceLost means the caller must shut down and reinitialize with a new
// ANativeWindow. Fatal means the renderer needs shutdown before reuse.
enum class DrawResult { Presented, Retry, SurfaceLost, InvalidFrame, Fatal };

#ifdef SKY_RENDER_TEST_HEADLESS
// Explicit host-only WSI/graphics smoke fixture; not a shipping fallback.
// A host test must opt in and supply a Vulkan implementation with
// VK_EXT_headless_surface, e.g. Mesa lavapipe.
struct HeadlessTestWindow {
    int width=64, height=64; // upright logical test dimensions
    // Test the SAME natural-extent/projection path without advertising a
    // non-identity transform unsupported by the actual headless WSI.
    SurfaceTransform simulate_pretransform=SurfaceTransform::Identity;
};
struct HeadlessTestImage {
    std::uint32_t width = 0, height = 0;
    std::vector<std::uint8_t> rgba8; // tightly packed rows, top to bottom
};
struct HeadlessTestStats {
    std::uint64_t geometry_uploads = 0;
    std::uint64_t texture_image_uploads = 0;
    std::uint64_t texture_upload_submissions = 0;
    std::uint64_t dynamic_geometry_uploads = 0;
    std::uint64_t dynamic_buffer_reallocations = 0;
};
#endif

class Renderer final {
public:
    Renderer();
    ~Renderer();
    Renderer(const Renderer&) = delete;
    Renderer& operator=(const Renderer&) = delete;

    // native_window must be ANativeWindow* on Android, non-null. The
    // renderer acquires/releases its own window reference. All methods
    // must be called on the same thread, serialized with lifecycle events.
    bool initialize(void* native_window);
    void shutdown() noexcept;
    void notify_resize() noexcept;
    DrawResult draw(const SceneFrame& frame);
    // Static-scene path: all vertices, indices, batches and textures must
    // remain unchanged at a given content_revision. Advance the token on
    // ANY content edit or mode switch; camera, clear and terrain_lighting
    // are dynamic. initialize/shutdown invalidate the cache automatically.
    // Use draw() instead if the caller cannot make this promise.
    DrawResult draw_cached(const SceneFrame& frame, std::uint64_t content_revision);
    // Independent per-frame world-space posed geometry, white material with
    // authored vertex colors and normals; no static revision change needed.
    // Empty dynamic mesh hides the proxy. Its indices and vertices may
    // change on every call; the renderer never retains caller-owned arrays.
    DrawResult draw_cached(const SceneFrame& frame, std::uint64_t content_revision,
                           const DynamicMesh& dynamic_mesh);
    // Indicates an active Vulkan instance/device/surface, not necessarily
    // a non-zero window extent. draw() handles temporary unavailable extent.
    [[nodiscard]] bool ready() const noexcept;
    [[nodiscard]] std::string last_error() const;
    [[nodiscard]] std::string surface_diagnostics() const;
#ifdef SKY_RENDER_TEST_HEADLESS
    std::array<std::uint8_t,4> test_readback_pixel(std::uint32_t x, std::uint32_t y);
    HeadlessTestImage test_readback_rgba8();
    [[nodiscard]] HeadlessTestStats test_stats() const noexcept;
#endif

private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};

} // namespace sky::render
