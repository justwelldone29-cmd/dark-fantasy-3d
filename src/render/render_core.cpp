#include <sky/render.hpp>

#include <cmath>
#include <algorithm>
#include <stdexcept>

namespace sky::render {
namespace {

bool finite(Vec3 v) noexcept {
    return std::isfinite(v.x) && std::isfinite(v.y) && std::isfinite(v.z);
}

bool valid_camera(const Camera& camera) noexcept {
    return finite(camera.position) && std::isfinite(camera.yaw) &&
           std::isfinite(camera.pitch) && std::isfinite(camera.fov_degrees) &&
           camera.fov_degrees > 1.0f && camera.fov_degrees < 179.0f;
}

Matrix4 multiply(const Matrix4& lhs, const Matrix4& rhs) noexcept {
    Matrix4 m{};
    for (unsigned col = 0; col != 4; ++col)
        for (unsigned row = 0; row != 4; ++row)
            for (unsigned k = 0; k != 4; ++k)
                m[col * 4 + row] += lhs[k * 4 + row] * rhs[col * 4 + k];
    return m;
}

float dot(Vec3 a, Vec3 b) noexcept { return a.x*b.x + a.y*b.y + a.z*b.z; }

} // namespace

std::uint32_t texture_mip_levels(std::uint32_t width,std::uint32_t height) noexcept {
    if (!width || !height || width > kMaxTextureDimension || height > kMaxTextureDimension) return 0;
    std::uint32_t levels=1;
    while (width>1 || height>1) {
        width=std::max(1u,width/2);height=std::max(1u,height/2);
        ++levels;
    }
    return levels;
}

std::size_t texture_mip_bytes(std::uint32_t width,std::uint32_t height) noexcept {
    if (!texture_mip_levels(width,height)) return 0;
    std::size_t bytes=0;
    do {
        bytes+=std::size_t(width)*height*4;
        if (width==1 && height==1) break;
        width=std::max(1u,width/2);height=std::max(1u,height/2);
    } while (true);
    return bytes;
}

bool validate_view(const SceneFrame& frame, std::string* reason) {
    auto reject = [reason](const char* text) {
        if (reason) *reason = text;
        return false;
    };
    if (!valid_camera(frame.camera)) return reject("invalid camera pose or field of view");
    for (const float channel : frame.clear) {
        if (!std::isfinite(channel)) return reject("non-finite clear color");
    }
    if (reason) reason->clear();
    return true;
}

bool validate_dynamic_mesh(const DynamicMesh& mesh, std::string* reason) {
    auto reject = [reason](const char* text) {
        if (reason) *reason = text;
        return false;
    };
    if (mesh.vertices.size() > kMaxDynamicVertices || mesh.indices.size() > kMaxDynamicIndices)
        return reject("dynamic mesh exceeds the renderer limits");
    if (mesh.indices.size() % 3 || (mesh.indices.empty() && mesh.vertices.size() % 3))
        return reject("dynamic mesh has partial triangles");
    for (const Vertex& v : mesh.vertices) {
        if (!finite(v.position) || !finite(v.color) || !finite(v.normal) ||
            !std::isfinite(v.uv[0]) || !std::isfinite(v.uv[1]))
            return reject("non-finite dynamic vertex data");
    }
    for (const auto i : mesh.indices) {
        if (i >= mesh.vertices.size()) return reject("dynamic index outside vertex array");
    }
    if (reason) reason->clear();
    return true;
}

bool validate_scene(const SceneFrame& frame, std::string* reason) {
    auto reject = [reason](const char* text) {
        if (reason) *reason = text;
        return false;
    };
    if (!validate_view(frame,reason)) return false;
    if (frame.vertices.size() > kMaxVertices || frame.indices.size() > kMaxIndices)
        return reject("scene exceeds the renderer mesh limits");
    if (frame.indices.size() % 3 != 0) return reject("triangle indices are not a multiple of three");
    if (frame.indices.empty() && !frame.vertices.empty() && frame.vertices.size() % 3 != 0)
        return reject("non-indexed triangle vertices are not a multiple of three");
    for (const Vertex& v : frame.vertices) {
        if (!finite(v.position) || !finite(v.color) || !finite(v.normal) ||
            !std::isfinite(v.uv[0]) || !std::isfinite(v.uv[1]))
            return reject("non-finite vertex data");
    }
    for (const auto i : frame.indices) {
        if (i >= frame.vertices.size()) return reject("mesh index outside vertex array");
    }
    if (frame.textures.size() > kMaxTextures) return reject("texture count exceeds renderer limit");
    std::size_t total_bytes = 0, mip_bytes = 0;
    for (const auto& texture : frame.textures) {
        if (!texture.width || !texture.height || texture.width > kMaxTextureDimension ||
            texture.height > kMaxTextureDimension)
            return reject("invalid or oversized texture dimensions");
        const std::size_t bytes = std::size_t(texture.width) * texture.height * 4;
        if (bytes != texture.rgba8.size()) return reject("RGBA8 texture size mismatch");
        if (bytes > kMaxTextureBytes - total_bytes) return reject("scene texture budget exceeded");
        total_bytes += bytes;
        const auto expanded = texture_mip_bytes(texture.width,texture.height);
        if (expanded > kMaxTextureMipBytes - mip_bytes)
            return reject("scene mipmapped texture budget exceeded");
        mip_bytes += expanded;
    }
    if (frame.batches.size() > kMaxBatches) return reject("mesh batch count exceeds renderer limit");
    if (!frame.batches.empty() && frame.indices.empty())
        return reject("textured mesh batches require indexed triangles");
    for (const auto& batch : frame.batches) {
        if (batch.first_index % 3 || !batch.index_count || batch.index_count % 3)
            return reject("invalid batch triangle range");
        if (batch.first_index > frame.indices.size() ||
            batch.index_count > frame.indices.size() - batch.first_index)
            return reject("batch index range outside mesh");
        if (batch.texture_index < -1 ||
            (batch.texture_index >= 0 && static_cast<std::size_t>(batch.texture_index) >= frame.textures.size()))
            return reject("batch texture index outside scene texture array");
    }
    if (reason) reason->clear();
    return true;
}

Matrix4 camera_view_projection(const Camera& camera, float aspect, float near_plane, float far_plane) {
    if (!valid_camera(camera) || !std::isfinite(aspect) || aspect <= 0 ||
        !std::isfinite(near_plane) || !std::isfinite(far_plane) ||
        near_plane <= 0 || far_plane <= near_plane)
        throw std::invalid_argument("invalid view projection parameters");

    const float sy = std::sin(camera.yaw), cy = std::cos(camera.yaw);
    const float sp = std::sin(camera.pitch), cp = std::cos(camera.pitch);
    const Vec3 right{cy, 0, sy};
    const Vec3 up{-sy*sp, cp, cy*sp};
    const Vec3 back{-sy*cp, -sp, cy*cp};
    const Matrix4 view{
        right.x, up.x, back.x, 0,
        right.y, up.y, back.y, 0,
        right.z, up.z, back.z, 0,
        -dot(right, camera.position), -dot(up, camera.position),
        -dot(back, camera.position), 1
    };
    constexpr float radians_per_degree = 0.017453292519943295769f;
    const float f = 1.0f / std::tan(0.5f * camera.fov_degrees * radians_per_degree);
    const float z = far_plane / (near_plane - far_plane);
    const Matrix4 projection{
        f/aspect, 0, 0, 0,
        0, -f, 0, 0,
        0, 0, z, -1,
        0, 0, near_plane*z, 0
    };
    return multiply(projection, view);
}

SurfaceLayout choose_surface_layout(SurfaceExtent logical,SurfaceExtent minimum,SurfaceExtent maximum,
                                    SurfaceTransform current,std::uint32_t supported) {
    using T=SurfaceTransform;
    auto fits=[&](SurfaceExtent e) {
        return e.width && e.height && e.width>=minimum.width && e.height>=minimum.height &&
               e.width<=maximum.width && e.height<=maximum.height;
    };
    auto has=[&](T t){return (supported & static_cast<std::uint32_t>(t))!=0;};
    const bool quarter=current==T::Rotate90 || current==T::Rotate270 ||
                       current==T::MirrorRotate90 || current==T::MirrorRotate270;
    const bool known=current==T::Identity || current==T::Rotate180 || current==T::Mirror ||
                     current==T::MirrorRotate180 || quarter;
    const auto natural=quarter?SurfaceExtent{logical.height,logical.width}:logical;
    if(known && has(current) && fits(natural)) return {logical,natural,current,current};
    // The WSI must be allowed to rotate/composite on platforms with fixed
    // dimensions which cannot accept a natural-sized pre-rotated image.
    if(has(T::Identity) && fits(logical)) return {logical,logical,current,T::Identity};
    if(has(T::Inherit) && fits(logical)) return {logical,logical,current,T::Inherit};
    throw std::invalid_argument("surface transform and image extent are incompatible");
}

Matrix4 surface_camera_view_projection(const Camera& camera,const SurfaceLayout& layout,
                                      float near_plane,float far_plane) {
    if(!layout.logical.width || !layout.logical.height || !layout.image.width || !layout.image.height)
        throw std::invalid_argument("invalid surface dimensions");
    const auto vp=camera_view_projection(camera,static_cast<float>(layout.logical.width)/layout.logical.height,
                                          near_plane,far_plane);
    using T=SurfaceTransform;
    // Image coordinates use a positive-height Vulkan viewport (Y down).
    // Reflect X first if required, then rotate clockwise; preserve Z and W.
    const auto t=layout.pre;
    float c=1,s=0,mirror=1;
    switch(t) {
        case T::Identity: case T::Inherit: break;
        case T::Mirror: mirror=-1;break;
        case T::Rotate90: c=0;s=1;break;
        case T::Rotate180: c=-1;break;
        case T::Rotate270: c=0;s=-1;break;
        case T::MirrorRotate90: mirror=-1;c=0;s=1;break;
        case T::MirrorRotate180: mirror=-1;c=-1;break;
        case T::MirrorRotate270: mirror=-1;c=0;s=-1;break;
        default: throw std::invalid_argument("unknown surface pretransform");
    }
    const Matrix4 pre{c*mirror,s*mirror,0,0, -s,c,0,0, 0,0,1,0, 0,0,0,1};
    return multiply(pre,vp);
}

#if !defined(__ANDROID__) && !defined(SKY_RENDER_TEST_HEADLESS)
// No fake CPU rasterizer: host builds only exercise validation/math.
// Android is the sole supported presentation backend in this milestone.
struct Renderer::Impl { std::string error = "presentation backend requires Android Vulkan"; };
Renderer::Renderer() : impl_(std::make_unique<Impl>()) {}
Renderer::~Renderer() = default;
bool Renderer::initialize(void*) { return false; }
void Renderer::shutdown() noexcept {}
void Renderer::notify_resize() noexcept {}
DrawResult Renderer::draw(const SceneFrame&) { return DrawResult::Fatal; }
DrawResult Renderer::draw_cached(const SceneFrame&, std::uint64_t) { return DrawResult::Fatal; }
DrawResult Renderer::draw_cached(const SceneFrame&, std::uint64_t, const DynamicMesh&) { return DrawResult::Fatal; }
bool Renderer::ready() const noexcept { return false; }
std::string Renderer::last_error() const { return impl_->error; }
std::string Renderer::surface_diagnostics() const { return "surface unavailable"; }
#endif

} // namespace sky::render
