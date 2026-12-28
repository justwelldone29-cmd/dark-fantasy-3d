#include <sky/render.hpp>

#include <cmath>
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

bool validate_scene(const SceneFrame& frame, std::string* reason) {
    auto reject = [reason](const char* text) {
        if (reason) *reason = text;
        return false;
    };
    if (!valid_camera(frame.camera)) return reject("invalid camera pose or field of view");
    for (const float channel : frame.clear) {
        if (!std::isfinite(channel)) return reject("non-finite clear color");
    }
    if (frame.vertices.size() > kMaxVertices || frame.indices.size() > kMaxIndices)
        return reject("scene exceeds the renderer mesh limits");
    if (frame.indices.size() % 3 != 0) return reject("triangle indices are not a multiple of three");
    if (frame.indices.empty() && !frame.vertices.empty() && frame.vertices.size() % 3 != 0)
        return reject("non-indexed triangle vertices are not a multiple of three");
    for (const Vertex& v : frame.vertices) {
        if (!finite(v.position) || !finite(v.color)) return reject("non-finite vertex data");
    }
    for (const auto i : frame.indices) {
        if (i >= frame.vertices.size()) return reject("mesh index outside vertex array");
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
bool Renderer::ready() const noexcept { return false; }
std::string Renderer::last_error() const { return impl_->error; }
#endif

} // namespace sky::render
