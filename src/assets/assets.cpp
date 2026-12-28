#include "sky/assets.hpp"

#include <algorithm>
#include <bit>
#include <cmath>
#include <limits>
#include <numbers>
#include <stdexcept>
#include <string>
#include <utility>

namespace sky::assets {
namespace {

[[noreturn]] void fail(const std::string& reason) {
    throw std::runtime_error("asset: " + reason);
}
std::size_t add(std::size_t a, std::size_t b) {
    if (b > std::numeric_limits<std::size_t>::max() - a) fail("size overflow");
    return a + b;
}
std::size_t mul(std::size_t a, std::size_t b) {
    if (a && b > std::numeric_limits<std::size_t>::max() / a) fail("size overflow");
    return a * b;
}
class Reader {
    Bytes bytes_;
    std::size_t p_ = 0;
public:
    explicit Reader(Bytes bytes) : bytes_(bytes) {}
    std::size_t pos() const { return p_; }
    std::size_t left() const { return bytes_.size() - p_; }
    void need(std::size_t n) const {
        if (n > left()) fail("truncated at relative offset " + std::to_string(p_));
    }
    Bytes take(std::size_t n) {
        need(n);
        const auto out = bytes_.subspan(p_, n);
        p_ += n;
        return out;
    }
    void skip(std::size_t n) { (void)take(n); }
    std::uint8_t u8() { return take(1)[0]; }
    std::uint16_t u16() {
        auto b = take(2);
        return static_cast<std::uint16_t>(std::uint16_t(b[0]) | (std::uint16_t(b[1]) << 8));
    }
    std::uint32_t u32() {
        auto b = take(4);
        return std::uint32_t(b[0]) | (std::uint32_t(b[1]) << 8) |
               (std::uint32_t(b[2]) << 16) | (std::uint32_t(b[3]) << 24);
    }
    std::int32_t i32() { return std::bit_cast<std::int32_t>(u32()); }
    std::uint64_t u64() {
        const auto lo = u32();
        return std::uint64_t(lo) | (std::uint64_t(u32()) << 32);
    }
    float f32() {
        const float f = std::bit_cast<float>(u32());
        if (!std::isfinite(f)) fail("non-finite float");
        return f;
    }
    float f16() {
        const auto h = u16();
        const int e = (h >> 10) & 31;
        const int fraction = h & 1023;
        if (e == 31) fail("non-finite half float");
        const float f = e == 0 ? std::ldexp(float(fraction), -24)
                               : std::ldexp(float(1024 + fraction), e - 25);
        return h & 0x8000 ? -f : f;
    }
    sky::Vec3 vec3() { return {f32(), f32(), f32()}; }
    std::string string(std::size_t n) {
        auto b = take(n);
        if (b.empty()) return {};
        return {reinterpret_cast<const char*>(b.data()), b.size()};
    }
    void end(const char* type) const {
        if (left()) fail(std::string(type) + " has unexpected trailing block bytes");
    }
};

void bound_file(Bytes bytes, const Limits& limits) {
    if (bytes.size() > limits.max_file_bytes) fail("file exceeds configured byte limit");
}
void bounded_count(std::size_t count, std::size_t max, const char* name) {
    if (count > max) fail(std::string(name) + " exceeds configured limit");
}
std::string size_string(Reader& r, const Limits& limits, std::size_t& total) {
    const auto n = r.u32();
    bounded_count(n, limits.max_string_bytes, "string length");
    total = add(total, n);
    bounded_count(total, limits.max_total_string_bytes, "string byte total");
    return r.string(n);
}
std::string export_string(Reader& r) {
    const auto n = r.u8();
    auto s = r.string(n);
    if (!s.empty()) {
        if (s.back() != '\0') fail("unterminated Bethesda export string");
        s.pop_back();
    }
    return s;
}
std::int32_t ref(Reader& r, const NifHeader& h) {
    const auto i = r.i32();
    if (i < -1 || (i >= 0 && std::size_t(i) >= h.blocks.size())) fail("block reference outside NIF table");
    return i;
}
std::uint32_t string_index(Reader& r, const NifHeader& h) {
    const auto i = r.u32();
    if (i != 0xffffffffu && std::size_t(i) >= h.strings.size()) fail("string reference outside NIF table");
    return i;
}
std::string_view type_name(const NifHeader& h, std::size_t i) {
    return h.block_types.at(h.blocks.at(i).type_index);
}
Reader block_reader(Bytes bytes, const NifHeader& h, std::size_t i) {
    const auto& b = h.blocks.at(i);
    return Reader(bytes.subspan(b.offset, b.size));
}
struct Unsupported { std::string reason; };
[[noreturn]] void unsupported(std::string reason) { throw Unsupported{std::move(reason)}; }

struct Object {
    std::uint32_t name = 0xffffffffu;
    NifTransform local;
    std::vector<std::int32_t> children;
    std::optional<std::size_t> mesh;
};
std::uint32_t read_object_net(Reader& r, const NifHeader& h) {
    auto name = string_index(r, h);
    const auto n = r.u32();
    r.need(mul(n, 4));
    for (std::uint32_t i = 0; i != n; ++i) (void)ref(r, h);
    (void)ref(r, h);  // controller; not evaluated in this module.
    return name;
}
Object read_av(Reader& r, const NifHeader& h) {
    Object o;
    o.name = read_object_net(r, h);
    (void)r.u32(); // Bethesda AV flags
    o.local.translation = r.vec3();
    for (float& v : o.local.rotation) v = r.f32();
    o.local.scale = r.f32();
    (void)ref(r, h); // collision reference
    return o;
}
void read_node(Reader& r, const NifHeader& h, Object& o, const Limits& limits,
               std::size_t& total_edges) {
    o = read_av(r, h);
    const auto n = r.u32();
    bounded_count(n, limits.max_blocks, "node child count");
    total_edges = add(total_edges, n);
    bounded_count(total_edges, limits.max_graph_edges, "NIF graph edge total");
    r.need(mul(n, 4));
    o.children.reserve(n);
    for (std::uint32_t i = 0; i != n; ++i) o.children.push_back(ref(r, h));
    const auto effects = r.u32();
    r.need(mul(effects, 4));
    for (std::uint32_t i = 0; i != effects; ++i) (void)ref(r, h);
    r.end("NiNode");
}

struct MeshBudget {
    std::size_t vertices{}, indices{}, string_bytes{}, slots{};
    const Limits& limits;
    void take_vertices(std::size_t n) {
        vertices = add(vertices, n);
        bounded_count(vertices, limits.max_vertices, "NIF decoded vertices");
    }
    void take_indices(std::size_t n) {
        indices = add(indices, n);
        bounded_count(indices, limits.max_indices, "NIF decoded indices");
    }
    void take_slots(std::size_t n) {
        slots = add(slots, n);
        bounded_count(slots, limits.max_texture_slots, "NIF total texture slots");
    }
    void take_strings(std::size_t n) {
        string_bytes = add(string_bytes, n);
        bounded_count(string_bytes, limits.max_total_string_bytes, "NIF copied metadata strings");
    }
};
void read_triangle_indices(Reader& r, NifMesh& mesh, std::size_t count, MeshBudget& budget) {
    const auto points = mul(count, 3);
    r.need(mul(points, 2));
    budget.take_indices(points);
    mesh.indices.reserve(points);
    for (std::size_t i = 0; i != points; ++i) {
        auto index = r.u16();
        if (index >= mesh.vertices.size()) fail("triangle index outside vertex array");
        mesh.indices.push_back(index);
    }
}
void read_le_geometry(Reader& r, const NifHeader& h, NifMesh& mesh, MeshBudget& budget) {
    (void)r.i32(); // group id
    const auto n = r.u16();
    r.skip(2); // keep/compress flags
    const bool present = r.u8() != 0;
    if (!present || !n) unsupported("NiTriShapeData has no inline vertices");
    r.need(mul(n, 12));
    budget.take_vertices(n);
    mesh.vertices.resize(n);
    for (auto& v : mesh.vertices) v.position = r.vec3();
    const auto flags = r.u16();
    (void)r.u32(); // material CRC
    mesh.has_normals = r.u8() != 0;
    if (mesh.has_normals) {
        for (auto& v : mesh.vertices) v.normal = r.vec3();
        if (flags & 0x1000u) {
            // Tangent/bitangent vectors are not consumed by M0 but are
            // validated and consumed in their documented array order.
            for (std::size_t i = 0; i != mul(n, 2); ++i) (void)r.vec3();
        }
    }
    (void)r.vec3(); (void)r.f32(); // bounding sphere
    mesh.has_colors = r.u8() != 0;
    if (mesh.has_colors) {
        for (auto& v : mesh.vertices) for (float& c : v.color) c = r.f32();
    }
    mesh.has_uv = (flags & 1u) != 0;
    if (mesh.has_uv) {
        for (auto& v : mesh.vertices) v.uv = {r.f32(), r.f32()};
    }
    (void)r.u16(); // consistency flags
    const auto additional = ref(r, h);
    if (additional >= 0) unsupported("NiTriShapeData has additional geometry data not yet supported");
    const auto tris = r.u16();
    const auto points = r.u32();
    if (points != mul(tris, 3)) fail("NiTriShapeData triangle point count mismatch");
    const bool has_tris = r.u8() != 0;
    if (!tris || !has_tris) unsupported("NiTriShapeData has no triangle array");
    read_triangle_indices(r, mesh, tris, budget);
    const auto groups = r.u16();
    for (std::uint16_t i = 0; i != groups; ++i) {
        const auto count = r.u16();
        r.need(mul(count, 2));
        for (std::uint16_t j = 0; j != count; ++j) {
            if (r.u16() >= n) fail("match-group index outside vertex array");
        }
    }
    r.end("NiTriShapeData");
}
void read_le_shape(Reader& r, Bytes bytes, const NifHeader& h, Object& o,
                   NifMesh& mesh, MeshBudget& budget) {
    o = read_av(r, h);
    const auto data = ref(r, h);
    mesh.has_skin = ref(r, h) >= 0;
    const auto materials = r.u32();
    r.need(mul(materials, 8));
    for (std::uint32_t j = 0; j != materials; ++j) (void)string_index(r, h);
    r.skip(mul(materials, 4)); // per-material extra data
    (void)r.i32(); // active material
    (void)r.u8(); // update flag
    mesh.shader_property = ref(r, h);
    (void)ref(r, h); // alpha property
    r.end("NiTriShape");
    if (data < 0 || type_name(h, std::size_t(data)) != "NiTriShapeData") {
        unsupported("NiTriShape does not reference NiTriShapeData");
    }
    mesh.data_block = std::size_t(data);
    auto dr = block_reader(bytes, h, std::size_t(data));
    read_le_geometry(dr, h, mesh, budget);
}

void read_sse_shape(Reader& r, const NifHeader& h, Object& o,
                    NifMesh& mesh, MeshBudget& budget) {
    o = read_av(r, h);
    (void)r.vec3(); (void)r.f32(); // bounding sphere
    mesh.has_skin = ref(r, h) >= 0;
    mesh.shader_property = ref(r, h);
    (void)ref(r, h); // alpha property
    const auto descriptor = r.u64();
    const auto tris = r.u16();
    const auto n = r.u16();
    const auto data_size = r.u32();
    const unsigned attrs = unsigned((descriptor >> 44) & 0xfffu);
    constexpr unsigned supported = 0x1u | 0x2u | 0x8u | 0x10u | 0x20u | 0x40u | 0x100u | 0x400u;
    if (!data_size || !tris || !n) unsupported("BSTriShape has no inline static geometry (possibly skin partition)");
    if ((attrs & ~supported) || !(attrs & 1u)) unsupported("BSTriShape unsupported vertex attribute layout");
    if ((attrs & 0x10u) && !(attrs & 0x8u)) unsupported("BSTriShape tangents without normals");
    // Stream 100 uses full 32-bit position (plus one 32-bit auxiliary value).
    const std::size_t stride = std::size_t(descriptor & 15u) * 4;
    std::size_t expected_stride = 16;
    mesh.has_uv = (attrs & 0x2u) != 0;
    mesh.has_normals = (attrs & 0x8u) != 0;
    mesh.has_colors = (attrs & 0x20u) != 0;
    auto attribute_offset = [&](unsigned bit_position, std::size_t width) {
        const auto actual = std::size_t((descriptor >> bit_position) & 15u) * 4;
        if (actual != expected_stride) unsupported("BSTriShape attribute offset not covered");
        expected_stride += width;
    };
    if (mesh.has_uv) attribute_offset(8,4);
    if (mesh.has_normals) attribute_offset(16,4);
    if ((attrs & 0x18u) == 0x18u) attribute_offset(20,4);
    if (mesh.has_colors) attribute_offset(24,4);
    if (attrs & 0x40u) { attribute_offset(28,12); mesh.has_skin = true; }
    if (attrs & 0x100u) attribute_offset(36,4);
    if (stride != expected_stride) unsupported("BSTriShape inline vertex stride not covered");
    const auto expected = add(mul(n, stride), mul(tris, 6));
    if (data_size != expected) fail("BSTriShape data size disagrees with vertex/triangle counts");
    r.need(add(expected, 4)); // includes subsequent particle-size field
    budget.take_vertices(n);
    mesh.vertices.resize(n);
    for (auto& v : mesh.vertices) {
        auto vr = Reader(r.take(stride));
        v.position = vr.vec3();
        if (attrs & 0x10u) (void)vr.f32(); else (void)vr.u32();
        if (mesh.has_uv) v.uv = {vr.f16(), vr.f16()};
        if (mesh.has_normals) {
            auto decode_normal = [&vr] { return float(vr.u8()) * (2.0f / 255.0f) - 1.0f; };
            v.normal = {decode_normal(), decode_normal(), decode_normal()};
            (void)vr.u8();
        }
        if ((attrs & 0x18u) == 0x18u) vr.skip(4); // tangent and bitangent auxiliary byte
        if (mesh.has_colors)
            for (float& c : v.color) c = float(vr.u8()) / 255.0f;
        if (attrs & 0x40u) {
            for (int j = 0; j != 4; ++j) (void)vr.f16();
            vr.skip(4); // bone indices, no skinning in this module yet
        }
        if (attrs & 0x100u) (void)vr.f32();
        vr.end("BSTriShape vertex");
    }
    read_triangle_indices(r, mesh, tris, budget);
    const auto particle_size = r.u32();
    if (particle_size) unsupported("BSTriShape particle payload is not implemented");
    r.end("BSTriShape");
}

sky::Vec3 rotate(const std::array<float, 9>& r, sky::Vec3 v) {
    return {r[0]*v.x + r[3]*v.y + r[6]*v.z,
            r[1]*v.x + r[4]*v.y + r[7]*v.z,
            r[2]*v.x + r[5]*v.y + r[8]*v.z};
}
sky::Vec3 transform_point(const NifTransform& t, sky::Vec3 p) {
    auto v = rotate(t.rotation, p);
    return {t.translation.x + t.scale*v.x,
            t.translation.y + t.scale*v.y,
            t.translation.z + t.scale*v.z};
}
void finite(sky::Vec3 v) {
    if (!std::isfinite(v.x) || !std::isfinite(v.y) || !std::isfinite(v.z))
        fail("NIF transform overflow");
}
NifTransform compose(const NifTransform& a, const NifTransform& b) {
    NifTransform out;
    out.translation = transform_point(a, b.translation);
    finite(out.translation);
    out.scale = a.scale * b.scale;
    if (!std::isfinite(out.scale)) fail("NIF hierarchical scale overflow");
    for (int c = 0; c != 3; ++c) {
        const auto v = rotate(a.rotation, {b.rotation[c*3], b.rotation[c*3+1], b.rotation[c*3+2]});
        finite(v);
        out.rotation[c*3]=v.x; out.rotation[c*3+1]=v.y; out.rotation[c*3+2]=v.z;
    }
    return out;
}

void attach_texture_paths(Bytes bytes, const NifHeader& h, NifMesh& mesh, MeshBudget& budget) {
    if (mesh.shader_property < 0) return;
    const auto shader = std::size_t(mesh.shader_property);
    if (type_name(h, shader) != "BSLightingShaderProperty") return;
    auto r = block_reader(bytes, h, shader);
    mesh.lighting_shader_type = r.u32(); // NiObjectNET prefix in these streams
    (void)read_object_net(r, h);
    r.skip(8); // shader flags 1/2
    mesh.shader_uv_offset = {r.f32(),r.f32()};
    mesh.shader_uv_scale = {r.f32(),r.f32()};
    const auto tex = ref(r, h);
    // Material extraction uses only the documented common prefix, not its
    // many shader-dependent trailing fields.
    if (tex < 0) return;
    if (type_name(h, std::size_t(tex)) != "BSShaderTextureSet") fail("lighting shader texture-set reference has wrong type");
    auto tr = block_reader(bytes, h, std::size_t(tex));
    const auto n = tr.u32();
    bounded_count(n, 256, "shader texture slots");
    budget.take_slots(n);
    mesh.texture_paths.reserve(n);
    for (std::uint32_t i = 0; i != n; ++i) {
        const auto len = tr.u32();
        bounded_count(len, budget.limits.max_string_bytes, "shader texture path length");
        budget.take_strings(len);
        mesh.texture_paths.push_back(tr.string(len));
    }
    tr.end("BSShaderTextureSet");
}

constexpr std::uint32_t fourcc(char a, char b, char c, char d) {
    return std::uint32_t(static_cast<std::uint8_t>(a)) |
           (std::uint32_t(static_cast<std::uint8_t>(b)) << 8) |
           (std::uint32_t(static_cast<std::uint8_t>(c)) << 16) |
           (std::uint32_t(static_cast<std::uint8_t>(d)) << 24);
}
std::size_t block_bytes(DdsFormat f) {
    switch (f) {
    case DdsFormat::bc1: case DdsFormat::bc4_unorm: case DdsFormat::bc4_snorm: return 8;
    case DdsFormat::bc2: case DdsFormat::bc3: case DdsFormat::bc5_unorm:
    case DdsFormat::bc5_snorm: case DdsFormat::bc6h_ufloat: case DdsFormat::bc6h_sfloat:
    case DdsFormat::bc7: return 16;
    default: return 0;
    }
}
bool contiguous(std::uint32_t mask) {
    if (!mask) return false;
    const auto m = mask >> std::countr_zero(mask);
    return (m & (m + 1u)) == 0;
}
void validate_masks(const DdsImage& image) {
    const auto bpp = image.bits_per_pixel;
    if (bpp != 8 && bpp != 16 && bpp != 24 && bpp != 32)
        fail("legacy DDS RGB bit count is not covered");
    const auto r = image.red_mask, g = image.green_mask, b = image.blue_mask, a = image.alpha_mask;
    if (!contiguous(r) || !contiguous(g) || !contiguous(b) || (a && !contiguous(a)))
        fail("DDS invalid noncontiguous RGB(A) masks");
    if ((r & g) || (r & b) || (r & a) || (g & b) || (g & a) || (b & a)) fail("DDS channel masks overlap");
    if (bpp < 32 && ((r|g|b|a) >> bpp)) fail("DDS channel masks extend outside pixel");
}
void set_dxgi(DdsImage& image, std::uint32_t code) {
    image.dxgi_format = code;
    switch (code) {
    case 28: case 29: image.format = DdsFormat::rgba8; image.bits_per_pixel = 32; image.srgb = code == 29; break;
    case 87: case 91: image.format = DdsFormat::bgra8; image.bits_per_pixel = 32; image.srgb = code == 91; break;
    case 88: case 93: image.format = DdsFormat::bgrx8; image.bits_per_pixel = 32; image.srgb = code == 93; break;
    case 85: image.format = DdsFormat::rgb_masked; image.bits_per_pixel=16; image.red_mask=0xf800; image.green_mask=0x07e0; image.blue_mask=0x001f; break;
    case 86: image.format = DdsFormat::rgb_masked; image.bits_per_pixel=16; image.red_mask=0x7c00; image.green_mask=0x03e0; image.blue_mask=0x001f; image.alpha_mask=0x8000; break;
    case 115: image.format = DdsFormat::rgb_masked; image.bits_per_pixel=16; image.red_mask=0x0f00; image.green_mask=0x00f0; image.blue_mask=0x000f; image.alpha_mask=0xf000; break;
    case 71: case 72: image.format = DdsFormat::bc1; image.srgb = code == 72; break;
    case 74: case 75: image.format = DdsFormat::bc2; image.srgb = code == 75; break;
    case 77: case 78: image.format = DdsFormat::bc3; image.srgb = code == 78; break;
    case 80: image.format = DdsFormat::bc4_unorm; break;
    case 81: image.format = DdsFormat::bc4_snorm; break;
    case 83: image.format = DdsFormat::bc5_unorm; break;
    case 84: image.format = DdsFormat::bc5_snorm; break;
    case 95: image.format = DdsFormat::bc6h_ufloat; break;
    case 96: image.format = DdsFormat::bc6h_sfloat; break;
    case 98: case 99: image.format = DdsFormat::bc7; image.srgb = code == 99; break;
    default: fail("unsupported or typeless DXGI format " + std::to_string(code));
    }
}

using Rgba = std::array<std::uint8_t, 4>;
Rgba color565(std::uint16_t c) {
    const auto r = (c >> 11) & 31u, g = (c >> 5) & 63u, b = c & 31u;
    return {std::uint8_t((r << 3) | (r >> 2)), std::uint8_t((g << 2) | (g >> 4)),
            std::uint8_t((b << 3) | (b >> 2)), 255};
}
std::array<Rgba, 16> decode_color_block(Bytes block, bool force_four_colors) {
    Reader r(block);
    const auto c0 = r.u16(), c1 = r.u16();
    std::array<Rgba, 4> pal{};
    pal[0] = color565(c0); pal[1] = color565(c1);
    if (c0 > c1 || force_four_colors) {
        for (int i = 0; i != 3; ++i) {
            pal[2][i] = std::uint8_t((2u * pal[0][i] + pal[1][i]) / 3u);
            pal[3][i] = std::uint8_t((pal[0][i] + 2u * pal[1][i]) / 3u);
        }
        pal[2][3] = pal[3][3] = 255;
    } else {
        for (int i = 0; i != 3; ++i) pal[2][i] = std::uint8_t((unsigned(pal[0][i]) + pal[1][i]) / 2);
        pal[2][3] = 255;
        pal[3] = {0,0,0,0};
    }
    auto indices = r.u32();
    std::array<Rgba,16> out{};
    for (auto& pixel : out) { pixel = pal[indices & 3u]; indices >>= 2; }
    return out;
}
std::array<std::uint8_t,16> decode_bc_alpha(Bytes block) {
    Reader r(block);
    std::array<std::uint8_t,8> pal{};
    pal[0]=r.u8(); pal[1]=r.u8();
    if (pal[0] > pal[1]) {
        for (unsigned i=1;i<=6;++i) pal[i+1]=std::uint8_t(((7-i)*pal[0]+i*pal[1])/7);
    } else {
        for (unsigned i=1;i<=4;++i) pal[i+1]=std::uint8_t(((5-i)*pal[0]+i*pal[1])/5);
        pal[6]=0; pal[7]=255;
    }
    std::uint64_t bits=0;
    for (unsigned i=0;i!=6;++i) bits |= std::uint64_t(r.u8()) << (8*i);
    std::array<std::uint8_t,16> out{};
    for (auto& pix : out) { pix=pal[bits&7u]; bits>>=3; }
    return out;
}
std::uint8_t channel(std::uint32_t pixel, std::uint32_t mask, std::uint8_t absent) {
    if (!mask) return absent;
    const auto shift = std::countr_zero(mask);
    const auto max = mask >> shift, val = (pixel & mask) >> shift;
    return std::uint8_t((std::uint64_t(val) * 255 + max / 2u) / max);
}

constexpr std::string_view obl_line="Gamebryo File Format, Version 20.0.0.5\n";
bool oblivion_header(Bytes bytes) {
    return bytes.size()>=obl_line.size()&&std::equal(obl_line.begin(),obl_line.end(),bytes.begin());
}
// TES IV files predate the block-size and indexed-string tables. Parse the
// documented sequential layouts in order; an unknown type has no safely
// recoverable boundary. This deliberately does not scan for guessed offsets.
struct OblBlock {
    std::optional<Object> object;
    std::string name;
    std::optional<NifMesh> data;
    std::int32_t data_ref=-1,texture_property=-1,base_source=-1;
    bool shape=false,strip=false,skin=false,usable=true;
    std::uint32_t base_uv=0;
    bool base_transform=false;
    std::optional<std::string> external_path;
};
void obl_refs(Reader& r,const NifHeader& h,const Limits& limits) {
    auto n=r.u32();bounded_count(n,limits.max_graph_edges,"Oblivion reference list");r.need(mul(n,4));
    for(std::uint32_t i=0;i<n;++i)(void)ref(r,h);
}
std::string obl_net(Reader& r,const NifHeader& h,MeshBudget& budget) {
    auto name=size_string(r,budget.limits,budget.string_bytes);
    obl_refs(r,h,budget.limits);(void)ref(r,h);
    return name;
}
Object obl_av(Reader& r,const NifHeader& h,MeshBudget& budget,OblBlock& info) {
    Object o;info.name=obl_net(r,h,budget);(void)r.u16(); // pre-stream-27 flags
    o.local.translation=r.vec3();for(float& v:o.local.rotation)v=r.f32();o.local.scale=r.f32();
    const auto n=r.u32();bounded_count(n,budget.limits.max_blocks,"Oblivion AV property references");r.need(mul(n,4));
    for(std::uint32_t i=0;i<n;++i) {
        const auto prop=ref(r,h);
        if(prop>=0&&type_name(h,std::size_t(prop))=="NiTexturingProperty") {
            if(info.texture_property>=0&&info.texture_property!=prop)fail("multiple legacy texturing properties on one object");
            info.texture_property=prop;
        }
    }
    (void)ref(r,h);return o; // collision reference
}
Object obl_node(Reader& r,const NifHeader& h,MeshBudget& budget,OblBlock& info,std::size_t& edges) {
    auto o=obl_av(r,h,budget,info);const auto n=r.u32();
    bounded_count(n,budget.limits.max_blocks,"Oblivion node child count");
    edges=add(edges,n);bounded_count(edges,budget.limits.max_graph_edges,"Oblivion scene graph edges");
    r.need(mul(n,4));o.children.reserve(n);
    for(std::uint32_t i=0;i<n;++i)o.children.push_back(ref(r,h));
    obl_refs(r,h,budget.limits);return o; // effects
}
NifMesh obl_geometry(Reader& r,const NifHeader& h,MeshBudget& budget,OblBlock& info,bool strips) {
    NifMesh m;(void)r.i32();const auto n=r.u16();r.skip(2); // group ID, keep/compress flags
    const bool present=r.u8()!=0;
    info.usable=present&&n!=0;
    budget.take_vertices(n);m.vertices.resize(n);
    if(present){r.need(mul(n,12));for(auto& v:m.vertices)v.position=r.vec3();}
    const auto flags=r.u16(); // TES IV NiGeometryDataFlags; no material CRC
    m.has_normals=r.u8()!=0;
    if(m.has_normals) {
        r.need(mul(n,12));for(auto& v:m.vertices)v.normal=r.vec3();
        if(flags&0x1000u){for(std::size_t k=0;k<mul(n,2);++k)(void)r.vec3();}
    }
    (void)r.vec3();(void)r.f32();m.has_colors=r.u8()!=0;
    if(m.has_colors){r.need(mul(n,16));for(auto& v:m.vertices)for(auto& c:v.color)c=r.f32();}
    const auto sets=std::uint32_t(flags&63u);m.has_uv=sets!=0;
    r.need(mul(mul(n,sets),8));
    for(std::uint32_t set=0;set<sets;++set)for(auto& v:m.vertices) {
        const std::array<float,2> uv{r.f32(),r.f32()};if(set==0)v.uv=uv;
    }
    (void)r.u16(); // consistency
    if(ref(r,h)>=0)info.usable=false; // additional geometry is not evaluated
    const auto triangles=r.u16();
    if(!strips) {
        const auto points=r.u32();if(points!=mul(triangles,3))fail("Oblivion triangle point count mismatch");
        const bool has_triangles=r.u8()!=0;
        if(has_triangles&&triangles)read_triangle_indices(r,m,triangles,budget);else info.usable=false;
        const auto groups=r.u16();
        for(std::uint16_t i=0;i<groups;++i){const auto count=r.u16();r.need(mul(count,2));
            for(std::uint16_t j=0;j<count;++j)if(r.u16()>=n)fail("Oblivion match-group vertex index out of range");}
    }else{
        const auto count=r.u16();r.need(mul(count,2));std::vector<std::uint16_t> lengths;lengths.reserve(count);
        std::size_t total=0,candidate_triangles=0;
        for(std::uint16_t i=0;i<count;++i){auto len=r.u16();lengths.push_back(len);total=add(total,len);if(len>2)candidate_triangles=add(candidate_triangles,len-2);}
        const bool has_points=r.u8()!=0;
        if(has_points){
            bounded_count(total,budget.limits.max_indices,"Oblivion strip points");
            bounded_count(mul(candidate_triangles,3),budget.limits.max_indices,"Oblivion strip triangle budget");r.need(mul(total,2));
            for(auto len:lengths){std::uint16_t a=0,b=0;
                for(std::uint32_t j=0;j<len;++j){const auto c=r.u16();if(c>=n)fail("Oblivion strip vertex index out of range");
                    if(j>=2&&a!=b&&b!=c&&a!=c){budget.take_indices(3);
                        if(j&1u)m.indices.insert(m.indices.end(),{b,a,c});else m.indices.insert(m.indices.end(),{a,b,c});}
                    a=b;b=c;}}
            if(triangles!=candidate_triangles&&triangles!=m.indices.size()/3)fail("Oblivion strip triangle count mismatch");
        }else info.usable=false;
        if(m.indices.empty())info.usable=false;
    }
    return m;
}
struct OblTexDesc {std::int32_t source=-1;std::uint32_t uv_set=0;bool transform=false;};
OblTexDesc obl_texdesc(Reader& r,const NifHeader& h) {
    OblTexDesc d;d.source=ref(r,h);(void)r.u32();(void)r.u32(); // clamp/filter
    d.uv_set=r.u32();d.transform=r.u8()!=0;
    if(d.transform){for(int i=0;i<5;++i)(void)r.f32();(void)r.u32();(void)r.f32();(void)r.f32();}
    return d;
}
void obl_texturing(Reader& r,const NifHeader& h,MeshBudget& budget,OblBlock& info) {
    (void)obl_net(r,h,budget);(void)r.u32(); // apply mode
    const auto count=r.u32();bounded_count(count,10,"Oblivion regular texture map count");
    // Base/dark/detail/gloss/glow bools always present; bump/decal slots
    // depend on count. Only the documented base slot is a diffuse candidate.
    for(unsigned i=0;i<5;++i)if(r.u8()!=0){budget.take_slots(1);auto d=obl_texdesc(r,h);
        if(i==0){info.base_source=d.source;info.base_uv=d.uv_set;info.base_transform=d.transform;}}
    if(count>5&&r.u8()!=0){budget.take_slots(1);(void)obl_texdesc(r,h);for(int i=0;i<6;++i)(void)r.f32();}
    for(unsigned i=6;i<count;++i)if(r.u8()!=0){budget.take_slots(1);(void)obl_texdesc(r,h);}
    auto shader_maps=r.u32();bounded_count(shader_maps,256,"Oblivion shader texture map count");
    for(std::uint32_t i=0;i<shader_maps;++i)if(r.u8()!=0){budget.take_slots(1);(void)obl_texdesc(r,h);(void)r.u32();}
}
void obl_source(Reader& r,const NifHeader& h,MeshBudget& budget,OblBlock& info) {
    (void)obl_net(r,h,budget);const auto external=r.u8();if(external>1)fail("invalid Oblivion texture source kind");
    auto src=size_string(r,budget.limits,budget.string_bytes);(void)ref(r,h); // NiPixelData reference
    r.skip(12); // FormatPrefs
    (void)r.u8();(void)r.u8(); // static, Direct Render
    if(external)info.external_path=std::move(src);
}
bool obl_property(Reader& r,const NifHeader& h,MeshBudget& budget,std::string_view type) {
    std::size_t floats=0,bytes=0;
    if(type=="NiMaterialProperty")floats=14; // ambient/diffuse/specular/emissive + gloss/alpha
    else if(type=="NiAlphaProperty")bytes=3;
    else if(type=="NiSpecularProperty"||type=="NiShadeProperty"||type=="NiWireframeProperty"||type=="NiDitherProperty")bytes=2;
    else if(type=="NiVertexColorProperty")bytes=10;
    else if(type=="NiZBufferProperty")bytes=6;
    else if(type=="NiStencilProperty")bytes=29;
    else if(type=="NiFogProperty"){bytes=2;floats=4;}
    else return false;
    (void)obl_net(r,h,budget);r.skip(bytes);for(std::size_t i=0;i<floats;++i)(void)r.f32();return true;
}
bool obl_extra(Reader& r,MeshBudget& budget,std::string_view type) {
    if(type!="NiStringExtraData"&&type!="NiBinaryExtraData"&&type!="NiIntegerExtraData"&&type!="BSXFlags"&&
       type!="NiFloatExtraData"&&type!="NiBooleanExtraData"&&type!="NiFloatsExtraData"&&type!="NiStringsExtraData"&&
       type!="NiVectorExtraData"&&type!="NiIntegersExtraData"&&type!="BSFurnitureMarker")return false;
    (void)size_string(r,budget.limits,budget.string_bytes);
    if(type=="NiStringExtraData")(void)size_string(r,budget.limits,budget.string_bytes);
    else if(type=="NiBinaryExtraData")r.skip(r.u32());
    else if(type=="NiBooleanExtraData")r.skip(1);
    else if(type=="NiFloatsExtraData"||type=="NiIntegersExtraData")r.skip(mul(r.u32(),4));
    else if(type=="NiStringsExtraData"){auto n=r.u32();bounded_count(n,budget.limits.max_strings,"Oblivion extra strings");for(std::uint32_t i=0;i<n;++i)(void)size_string(r,budget.limits,budget.string_bytes);}
    else if(type=="NiVectorExtraData")r.skip(16);
    else if(type=="BSFurnitureMarker")r.skip(mul(r.u32(),16));
    else r.skip(4);
    return true;
}
bool obl_collision(Reader& r,const NifHeader& h,const Limits& limits,std::string_view type) {
    // Consume only documented structural collision fields. No Havok code or
    // collision simulation is executed; MOPP data remains opaque.
    if(type=="bhkCollisionObject"||type=="bhkPCollisionObject"||type=="bhkSPCollisionObject"||type=="bhkBlendCollisionObject") {
        (void)ref(r,h);r.skip(2);(void)ref(r,h);if(type=="bhkBlendCollisionObject")r.skip(8);
    }else if(type=="bhkRigidBody"||type=="bhkRigidBodyT") {
        (void)ref(r,h);r.skip(4+20+4); // filter, world info, entity info
        r.skip(20+128+32+4+12); // documented BS11 bhkRigidBodyCInfo550_660 groups
        obl_refs(r,h,limits);r.skip(4);
    }else if(type=="bhkMoppBvTreeShape") {
        (void)ref(r,h);r.skip(16);const auto data=r.u32();r.skip(16);r.skip(data);
    }else if(type=="bhkPackedNiTriStripsShape") {
        const auto n=r.u16();r.skip(mul(n,12));r.skip(52);(void)ref(r,h);
    }else if(type=="hkPackedNiTriStripsData") {
        const auto n=r.u32();bounded_count(mul(n,3),limits.max_indices,"packed collision indices");
        r.need(mul(n,20));std::uint16_t largest=0;
        for(std::uint32_t i=0;i<n;++i){for(int j=0;j<3;++j)largest=std::max(largest,r.u16());r.skip(14);}
        const auto v=r.u32();bounded_count(v,limits.max_vertices,"packed collision vertices");if(n&&largest>=v)fail("packed collision index out of range");r.skip(mul(v,12));
    }else if(type=="bhkNiTriStripsShape") {
        r.skip(48);obl_refs(r,h,limits);r.skip(mul(r.u32(),4));
    }else if(type=="bhkListShape") {
        obl_refs(r,h,limits);r.skip(28);r.skip(mul(r.u32(),4));
    }else if(type=="bhkSphereShape")r.skip(8);
    else if(type=="bhkBoxShape")r.skip(32);
    else if(type=="bhkCapsuleShape")r.skip(48);
    else if(type=="bhkCylinderShape")r.skip(64);
    else if(type=="bhkConvexVerticesShape") {
        r.skip(32);auto n=r.u32();bounded_count(n,limits.max_vertices,"collision convex vertices");r.skip(mul(n,16));
        n=r.u32();bounded_count(n,limits.max_vertices,"collision convex planes");r.skip(mul(n,16));
    }else if(type=="bhkTransformShape"||type=="bhkConvexTransformShape") {
        (void)ref(r,h);r.skip(80);
    }else if(type=="bhkAabbPhantom"||type=="bhkSimpleShapePhantom") {
        (void)ref(r,h);r.skip(24+8+(type=="bhkAabbPhantom"?32:64));
    }else return false;
    return true;
}

NifDocument parse_oblivion(Bytes bytes,const Limits& limits) {
    bound_file(bytes,limits);Reader r(bytes);r.skip(obl_line.size());
    NifDocument doc;auto& h=doc.header;h.has_serialized_block_sizes=false;
    h.version=r.u32();if(h.version!=0x14000005u)fail("Oblivion NIF binary version mismatch");
    h.endian=r.u8();if(h.endian!=1)fail("big-endian Oblivion NIF not supported");
    h.user_version=r.u32();if(h.user_version!=10&&h.user_version!=11)fail("Oblivion NIF user version must be 10 or 11");
    const auto n=r.u32();bounded_count(n,limits.max_blocks,"Oblivion block count");
    h.bs_version=r.u32();if(h.bs_version!=11)fail("Oblivion NIF requires Bethesda stream 11");
    h.author=export_string(r);h.process_script=export_string(r);h.export_script=export_string(r);
    const auto types=r.u16();bounded_count(types,limits.max_strings,"Oblivion block types");
    if((!types&&n)||types>32767)fail("invalid Oblivion type count");
    MeshBudget budget{0,0,0,0,limits};h.block_types.reserve(types);
    for(std::uint16_t i=0;i<types;++i){auto t=size_string(r,limits,budget.string_bytes);if(t.empty()||t.size()>256||t.find('\0')!=std::string::npos)fail("invalid Oblivion block type");h.block_types.push_back(std::move(t));}
    r.need(mul(n,2));h.blocks.resize(n);
    for(auto& b:h.blocks){b.type_index=r.u16();if(b.type_index>=types)fail("Oblivion block type index outside table");}
    const auto groups=r.u32();bounded_count(groups,limits.max_blocks,"Oblivion group count");r.skip(mul(groups,4));h.payload_offset=r.pos();
    std::vector<OblBlock> blocks(n);std::size_t edges=0;
    auto diagnostic=[&](std::size_t i,std::string reason){if(doc.diagnostics.size()<limits.max_blocks)doc.diagnostics.push_back({i,std::move(reason)});};
    for(std::size_t i=0;i<n;++i){
        auto& b=h.blocks[i];auto& info=blocks[i];const auto type=type_name(h,i);b.offset=r.pos();
        if(type=="NiNode"||type=="NiBone"||type=="NiBillboardNode"||type=="NiSwitchNode"||type=="NiLODNode") {
            auto object=obl_node(r,h,budget,info,edges);
            if(type=="NiBillboardNode"){(void)r.u16();diagnostic(i,"billboard orientation not evaluated");}
            else if(type=="NiSwitchNode"||type=="NiLODNode"){
                (void)r.u16();const auto active=r.u32();
                if(type=="NiLODNode"){(void)ref(r,h);diagnostic(i,"camera-dependent LOD selection not evaluated");}
                else if(active<object.children.size()){auto selected=object.children[active];object.children={selected};info.object=std::move(object);}
                else diagnostic(i,"switch node has no valid active child");
            }else info.object=std::move(object);
        }else if(type=="NiTriShape"||type=="NiTriStrips") {
            info.object=obl_av(r,h,budget,info);info.shape=true;info.strip=type=="NiTriStrips";
            info.data_ref=ref(r,h);info.skin=ref(r,h)>=0;
            if(r.u8()!=0){(void)size_string(r,limits,budget.string_bytes);(void)r.i32();} // legacy MaterialData shader name/extra
        }else if(type=="NiTriShapeData"||type=="NiTriStripsData")info.data=obl_geometry(r,h,budget,info,type=="NiTriStripsData");
        else if(type=="NiTexturingProperty")obl_texturing(r,h,budget,info);
        else if(type=="NiSourceTexture")obl_source(r,h,budget,info);
        else if(type=="NiRangeLODData"){r.skip(12);r.skip(mul(r.u32(),8));}
        else if(type=="NiScreenLODData"){r.skip(32);r.skip(mul(r.u32(),4));}
        else if(obl_property(r,h,budget,type)||obl_extra(r,budget,type)){}
        else if(obl_collision(r,h,limits,type))diagnostic(i,"collision block structurally read; physics not imported");
        else fail("unsupported unsized Oblivion NIF block "+std::to_string(i)+" ("+std::string(type)+"); cannot determine next boundary");
        b.size=r.pos()-b.offset;if(!b.size)fail("zero-size Oblivion block");
    }
    h.footer_offset=r.pos();const auto nr=r.u32();bounded_count(nr,limits.max_blocks,"Oblivion root count");r.need(mul(nr,4));
    for(std::uint32_t i=0;i<nr;++i){auto root=ref(r,h);if(root<0)fail("null Oblivion root reference");h.roots.push_back(root);}r.end("Oblivion footer");
    // Resolve geometry references only after all sequential objects are read.
    // Shared data is copied under an independent decoded output budget.
    MeshBudget output{0,0,0,0,limits};
    for(std::size_t i=0;i<n;++i){auto& info=blocks[i];if(!info.shape)continue;
        if(info.data_ref<0){diagnostic(i,"shape has no geometry reference");continue;}
        auto& data=blocks[std::size_t(info.data_ref)];const auto expected=info.strip?"NiTriStripsData":"NiTriShapeData";
        if(type_name(h,std::size_t(info.data_ref))!=expected||!data.data)fail("Oblivion shape geometry type mismatch");
        if(!data.usable){diagnostic(i,"geometry lacks supported inline vertices/triangles or has additional data");continue;}
        output.take_vertices(data.data->vertices.size());output.take_indices(data.data->indices.size());output.take_strings(info.name.size());
        bounded_count(add(doc.meshes.size(),1),limits.max_meshes,"Oblivion meshes");
        auto m=*data.data;m.source_block=i;m.data_block=std::size_t(info.data_ref);m.name=info.name;m.has_skin=info.skin;m.local_transform=info.object->local;
        if(m.has_skin)diagnostic(i,"skin reference present; rigid append disallowed");
        info.object->mesh=doc.meshes.size();doc.meshes.push_back(std::move(m));
    }
    // Static hierarchy and inherited NiTexturingProperty. Unknown/dynamic
    // node classes do not become fabricated transform roots.
    struct Visit{std::size_t index,depth;NifTransform parent;std::int32_t inherited;bool exit;};
    std::vector<std::uint8_t> state(n);std::vector<Visit> stack;bool ambiguous=false;
    for(auto raw:h.roots){const auto root=std::size_t(raw);if(state[root]==2)continue;
        if(!blocks[root].object){diagnostic(root,"unsupported or non-AV root");continue;}
        stack.push_back({root,1,{},-1,false});
        while(!stack.empty()){
            auto next=std::move(stack.back());stack.pop_back();if(next.exit){state[next.index]=2;continue;}
            auto& block=blocks[next.index];if(!block.object)continue;
            bounded_count(next.depth,limits.max_graph_depth,"Oblivion graph depth");
            if(state[next.index]==1)fail("cycle in Oblivion NIF graph");
            if(state[next.index]==2){ambiguous=true;diagnostic(next.index,"multiple parent graph not resolved");continue;}
            auto& o=*block.object;const auto world=compose(next.parent,o.local);state[next.index]=1;
            const auto prop=block.texture_property>=0?block.texture_property:next.inherited;
            if(o.mesh){auto& m=doc.meshes[*o.mesh];m.world_transform=world;m.world_transform_valid=true;
                if(prop>=0){auto& p=blocks[std::size_t(prop)];m.shader_property=prop;
                    if(p.base_source>=0){const auto source=std::size_t(p.base_source);if(type_name(h,source)!="NiSourceTexture")fail("Oblivion base texture source type mismatch");
                        m.legacy_base_uv_set=p.base_uv;m.legacy_base_transform=p.base_transform;
                        if(blocks[source].external_path){output.take_slots(1);output.take_strings(blocks[source].external_path->size());m.texture_paths.push_back(*blocks[source].external_path);}
                        else diagnostic(next.index,"embedded NiSourceTexture not decoded");
                        if(p.base_uv!=0||p.base_transform)diagnostic(next.index,"nonzero UV-set/texture transform not applied");
                    }
                }
            }
            stack.push_back({next.index,next.depth,{},-1,true});
            for(auto it=o.children.rbegin();it!=o.children.rend();++it)if(*it>=0){if(stack.size()>=limits.max_blocks)fail("Oblivion graph queue limit");stack.push_back({std::size_t(*it),next.depth+1,world,prop,false});}
        }
    }
    for(auto& m:doc.meshes){if(ambiguous)m.world_transform_valid=false;if(!m.world_transform_valid)diagnostic(m.source_block,"complete static root transform unavailable");}
    return doc;
}

} // namespace

NifHeader parse_nif_header(Bytes bytes, const Limits& limits) {
    if(oblivion_header(bytes))return parse_oblivion(bytes,limits).header;
    bound_file(bytes, limits);
    Reader r(bytes);
    std::string line;
    while (line.size() < 128) {
        auto c = r.u8();
        if (c == '\n') break;
        line.push_back(char(c));
    }
    if (line != "Gamebryo File Format, Version 20.2.0.7")
        fail("unsupported NIF text version (expected Gamebryo 20.2.0.7)");
    NifHeader h;
    h.version = r.u32();
    if (h.version != 0x14020007u) fail("NIF binary version disagrees with text version");
    h.endian = r.u8();
    if (h.endian != 1) fail("big-endian NIF is not supported");
    h.user_version = r.u32();
    const auto n = r.u32();
    bounded_count(n, limits.max_blocks, "NIF block count");
    if (h.user_version != 12) fail("NIF User Version is not Skyrim 12");
    h.bs_version = r.u32();
    if (h.bs_version != 83 && h.bs_version != 100) fail("NIF Bethesda stream version is not 83 or 100");
    h.author = export_string(r);
    h.process_script = export_string(r);
    h.export_script = export_string(r);
    const auto ntypes = r.u16();
    if ((!ntypes && n) || ntypes > 32767) fail("invalid NIF block-type count");
    bounded_count(ntypes, limits.max_strings, "NIF block-type count");
    std::size_t total = 0;
    h.block_types.reserve(ntypes);
    for (std::uint16_t i = 0; i != ntypes; ++i) {
        auto type = size_string(r, limits, total);
        if (type.empty() || type.size() > 256 || type.find('\0') != std::string::npos) fail("invalid NIF block type string");
        h.block_types.push_back(std::move(type));
    }
    r.need(mul(n, 6));
    h.blocks.resize(n);
    for (auto& b : h.blocks) {
        const auto ti = r.u16();
        // high bit is reserved for other stream families, not guessed here.
        if (ti >= ntypes) fail("NIF block type index outside table");
        b.type_index = ti;
    }
    for (auto& b : h.blocks) b.size = r.u32();
    const auto strings = r.u32();
    bounded_count(strings, limits.max_strings, "NIF string count");
    const auto maxlen = r.u32();
    bounded_count(maxlen, limits.max_string_bytes, "NIF declared longest string");
    r.need(mul(strings, 4));
    h.strings.reserve(strings);
    for (std::uint32_t i = 0; i != strings; ++i) {
        auto s = size_string(r, limits, total);
        if (s.size() > maxlen) fail("NIF string exceeds declared maximum length");
        h.strings.push_back(std::move(s));
    }
    const auto groups = r.u32();
    bounded_count(groups, limits.max_blocks, "NIF group count");
    r.skip(mul(groups, 4));
    h.payload_offset = r.pos();
    for (auto& b : h.blocks) {
        b.offset = r.pos();
        r.skip(b.size);
    }
    h.footer_offset = r.pos();
    const auto roots = r.u32();
    bounded_count(roots, limits.max_blocks, "NIF root count");
    r.need(mul(roots, 4));
    h.roots.reserve(roots);
    for (std::uint32_t i=0; i!=roots; ++i) {
        const auto index = ref(r, h);
        if (index < 0) fail("NIF null root reference");
        h.roots.push_back(index);
    }
    r.end("NIF footer");
    return h;
}

NifDocument parse_nif(Bytes bytes, const Limits& limits) {
    if(oblivion_header(bytes))return parse_oblivion(bytes,limits);
    NifDocument doc;
    doc.header = parse_nif_header(bytes, limits);
    const auto& h = doc.header;
    MeshBudget budget{0,0,0,0,limits};
    std::size_t total_edges = 0;
    std::vector<std::optional<Object>> objects(h.blocks.size());
    auto diagnostic = [&](std::size_t i, std::string s) {
        // At most a small multiple of the configurable block count.
        if (doc.diagnostics.size() < limits.max_blocks) doc.diagnostics.push_back({i,std::move(s)});
    };
    for (std::size_t i=0;i!=h.blocks.size();++i) {
        const auto type = type_name(h, i);
        auto r = block_reader(bytes, h, i);
        if (type == "NiNode" || type == "BSFadeNode") {
            Object o;
            read_node(r, h, o, limits, total_edges);
            objects[i] = std::move(o);
        } else if (type == "NiTriShape" || (type == "BSTriShape" && h.bs_version == 100)) {
            Object o;
            NifMesh mesh;
            mesh.source_block = i;
            try {
                if (type == "NiTriShape") read_le_shape(r, bytes, h, o, mesh, budget);
                else read_sse_shape(r, h, o, mesh, budget);
            } catch (const Unsupported& e) {
                diagnostic(i, e.reason);
                continue;
            }
            if (o.name != 0xffffffffu) {
                budget.take_strings(h.strings[o.name].size());
                mesh.name = h.strings[o.name];
            }
            mesh.local_transform = o.local;
            attach_texture_paths(bytes, h, mesh, budget);
            if (mesh.has_skin) diagnostic(i, "inline geometry extracted; skinning evaluation is not implemented");
            bounded_count(add(doc.meshes.size(),1), limits.max_meshes, "NIF decoded meshes");
            o.mesh = doc.meshes.size();
            doc.meshes.push_back(std::move(mesh));
            objects[i] = std::move(o);
        } else if (type == "BSTriShape" || type == "BSSubIndexTriShape" ||
                   type == "BSDynamicTriShape" || type == "NiTriStrips" ||
                   type == "BSLODTriShape" || type == "BSMeshLODTriShape") {
            diagnostic(i, "shape type/stream layout not implemented: " + std::string(type));
        }
    }
    // Traverse supported graph nodes iteratively; never recurse without a depth limit.
    struct Visit { std::size_t index, depth; NifTransform parent; bool exit; };
    std::vector<std::uint8_t> state(h.blocks.size(), 0);
    std::vector<Visit> stack;
    bool graph_ambiguous = false;
    for (auto root : h.roots) {
        const auto root_i = std::size_t(root);
        if (state[root_i] == 2) continue; // repeated root reference is harmless
        if (!objects[root_i]) {
            diagnostic(root_i, "root type not interpreted: " + std::string(type_name(h, root_i)));
            continue;
        }
        stack.push_back({root_i, 1, {}, false});
        while (!stack.empty()) {
            auto next = std::move(stack.back());
            stack.pop_back();
            if (next.exit) { state[next.index] = 2; continue; }
            if (!objects[next.index]) continue;
            bounded_count(next.depth, limits.max_graph_depth, "scene graph depth");
            if (state[next.index] == 1) fail("cycle in supported NIF scene graph");
            if (state[next.index] == 2) {
                diagnostic(next.index, "multiple graph parents are not resolved");
                graph_ambiguous = true;
                continue;
            }
            const auto& o = *objects[next.index];
            auto world = compose(next.parent, o.local);
            state[next.index] = 1;
            if (o.mesh) {
                auto& mesh = doc.meshes[*o.mesh];
                mesh.world_transform = world;
                mesh.world_transform_valid = true;
            }
            stack.push_back({next.index, next.depth, {}, true});
            for (auto it=o.children.rbegin();it!=o.children.rend();++it) {
                if (*it < 0) continue;
                if (stack.size() >= limits.max_blocks) fail("NIF graph work queue limit");
                stack.push_back({std::size_t(*it), next.depth+1, world, false});
            }
        }
    }
    if (graph_ambiguous)
        for (auto& mesh : doc.meshes) mesh.world_transform_valid = false;
    for (const auto& mesh : doc.meshes)
        if (!mesh.world_transform_valid)
            diagnostic(mesh.source_block, "complete root-to-mesh transform unavailable");
    return doc;
}

namespace {
using D3 = std::array<double,3>;
D3 cross(D3 a, D3 b) {
    return {a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]};
}
double dot(D3 a, D3 b) { return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]; }
D3 difference(sky::Vec3 a, sky::Vec3 b) {
    return {double(a.x)-b.x,double(a.y)-b.y,double(a.z)-b.z};
}
sky::Vec3 direction(D3 v) {
    const auto len = std::hypot(v[0],v[1],v[2]);
    if (!std::isfinite(len)) fail("NIF normal transform overflow");
    if (len == 0) return {0,0,0};
    return {float(v[0]/len),float(v[1]/len),float(v[2]/len)};
}
bool zero_normal(sky::Vec3 n) { return n.x==0 && n.y==0 && n.z==0; }
struct NormalTransform {
    // Cofactor columns are proportional to inverse-transpose columns.
    // Removing only the absolute determinant and absolute uniform scale
    // is safe because normals are normalized after transformation.
    D3 cofactor_x, cofactor_y, cofactor_z;
    bool flip{};
    explicit NormalTransform(const NifTransform& t) {
        for (auto v : t.rotation) if (!std::isfinite(v)) fail("invalid NIF rotation");
        if (!std::isfinite(t.scale) || t.scale==0) fail("singular or invalid NIF scale");
        const auto& r=t.rotation;
        const D3 x{r[0],r[1],r[2]},y{r[3],r[4],r[5]},z{r[6],r[7],r[8]};
        cofactor_x=cross(y,z);cofactor_y=cross(z,x);cofactor_z=cross(x,y);
        const auto det=dot(x,cofactor_x);
        if (!std::isfinite(det)||det==0) fail("singular or invalid NIF rotation");
        flip = (det<0) != (t.scale<0);
    }
    sky::Vec3 apply(sky::Vec3 n) const {
        finite(n);
        D3 v{};
        for(std::size_t i=0;i<3;++i) {
            v[i]=cofactor_x[i]*n.x+cofactor_y[i]*n.y+cofactor_z[i]*n.z;
            if(flip)v[i]=-v[i];
        }
        return direction({v[0],v[2],-v[1]});
    }
};
void validate_texture_index(const sky::SceneFrame& frame, std::int32_t index) {
    if (index < -1 || (index>=0 && std::size_t(index)>=frame.textures.size()))
        fail("SceneFrame texture index out of range");
}
} // namespace

void append_nif_mesh(const NifMesh& mesh, sky::SceneFrame& frame, float units,
                     std::int32_t texture_index) {
    if (!mesh.world_transform_valid || mesh.has_skin) fail("cannot append unresolved or skinned NIF mesh");
    if (!std::isfinite(units) || units <= 0) fail("invalid NIF unit conversion");
    if (mesh.indices.empty() || mesh.vertices.empty() || mesh.indices.size()%3)
        fail("NIF mesh is not a nonempty triangle list");
    constexpr auto max_index = std::size_t(std::numeric_limits<std::uint32_t>::max());
    const auto base = frame.vertices.size();
    if (base > max_index || mesh.vertices.size() > max_index - base) fail("SceneFrame index overflow");
    const auto first_index = frame.indices.size();
    if (first_index > max_index || mesh.indices.size() > max_index-first_index || first_index%3)
        fail("SceneFrame index-list range overflow or alignment");
    validate_texture_index(frame,texture_index);
    if (texture_index>=0 && (!mesh.has_uv || !normalised_diffuse_texture_path(mesh)))
        fail("textured NIF append requires source UVs and safe diffuse-slot metadata");
    std::size_t covered=0;
    for (const auto& batch : frame.batches) {
        validate_texture_index(frame,batch.texture_index);
        if (batch.first_index!=covered || batch.index_count==0 || batch.index_count%3 ||
            batch.index_count>first_index-covered)
            fail("existing SceneFrame batches do not cover contiguous triangle ranges");
        covered+=batch.index_count;
    }
    if (!frame.batches.empty() && covered!=first_index)
        fail("existing SceneFrame batches do not cover all prior indices");
    const bool legacy_prefix=frame.batches.empty()&&first_index!=0;
    const NormalTransform normal_matrix(mesh.world_transform);
    std::vector<sky::Vertex> verts;
    verts.reserve(mesh.vertices.size());
    bool need_geometry_normals=false;
    for (const auto& v : mesh.vertices) {
        const auto p = transform_point(mesh.world_transform, v.position);
        sky::Vec3 pos{p.x/units,p.z/units,-p.y/units};
        finite(pos);
        for (auto c : v.color) if (!std::isfinite(c)) fail("invalid vertex color");
        auto normal=mesh.has_normals?normal_matrix.apply(v.normal):sky::Vec3{};
        need_geometry_normals=need_geometry_normals||zero_normal(normal);
        auto uv=mesh.has_uv?v.uv:std::array<float,2>{0,0};
        for(auto c:uv)if(!std::isfinite(c))fail("invalid vertex UV");
        verts.push_back({pos,{std::clamp(v.color[0],0.0f,1.0f),
                             std::clamp(v.color[1],0.0f,1.0f),
                             std::clamp(v.color[2],0.0f,1.0f)},normal,uv});
    }
    for (auto i : mesh.indices) if (i >= mesh.vertices.size()) fail("NIF mesh index out of range");
    if(need_geometry_normals) {
        // Fill only absent or zero-length source normals from the transformed
        // triangle area vectors. Unused/degenerate vertices stay zero.
        std::vector<D3> sums(verts.size());
        for (std::size_t i=0;i<mesh.indices.size();i+=3) {
            auto a=mesh.indices[i],b=mesh.indices[i+1],c=mesh.indices[i+2];
            if(normal_matrix.flip)std::swap(b,c);
            const auto v=cross(difference(verts[b].position,verts[a].position),
                               difference(verts[c].position,verts[a].position));
            for(auto index:{a,b,c})if(zero_normal(verts[index].normal))
                for(std::size_t j=0;j<3;++j)sums[index][j]+=v[j];
        }
        for(std::size_t i=0;i<verts.size();++i)
            if(zero_normal(verts[i].normal))verts[i].normal=direction(sums[i]);
    }
    frame.vertices.reserve(add(frame.vertices.size(), verts.size()));
    frame.indices.reserve(add(frame.indices.size(), mesh.indices.size()));
    frame.batches.reserve(add(frame.batches.size(),legacy_prefix?2:1));
    frame.vertices.insert(frame.vertices.end(),verts.begin(),verts.end());
    for (std::size_t i=0;i<mesh.indices.size();i+=3) {
        frame.indices.push_back(std::uint32_t(base+mesh.indices[i]));
        const bool flip = normal_matrix.flip;
        frame.indices.push_back(std::uint32_t(base+mesh.indices[i+(flip?2:1)]));
        frame.indices.push_back(std::uint32_t(base+mesh.indices[i+(flip?1:2)]));
    }
    if(legacy_prefix)frame.batches.push_back({0,std::uint32_t(first_index),-1});
    frame.batches.push_back({std::uint32_t(first_index),std::uint32_t(mesh.indices.size()),texture_index});
}

std::optional<std::string> normalise_texture_path(std::string_view raw) {
    if (raw.empty() || raw.size() > 4096) return std::nullopt;
    std::string out;
    out.reserve(raw.size());
    for (unsigned char c : raw) {
        if (c == '\\') c = '/';
        if (c < 32 || c >= 127 || c == ':' || c == '*' || c == '?' || c == '"' ||
            c == '<' || c == '>' || c == '|') return std::nullopt;
        if (c >= 'A' && c <= 'Z') c = static_cast<unsigned char>(c - 'A' + 'a');
        out.push_back(char(c));
    }
    if (!out.starts_with("textures/") || out.back() == '/' || !out.ends_with(".dds"))
        return std::nullopt;
    std::size_t start = 0;
    while (start < out.size()) {
        const auto slash = out.find('/', start);
        const auto part = std::string_view(out).substr(start, slash == std::string::npos ? out.size()-start : slash-start);
        if (part.empty() || part=="." || part==".." || part.back()==' ' || part.back()=='.')
            return std::nullopt;
        if (slash == std::string::npos) break;
        start=slash+1;
    }
    return out;
}

std::optional<std::string> normalised_diffuse_texture_path(const NifMesh& mesh) {
    const bool legacy=mesh.legacy_base_uv_set&&*mesh.legacy_base_uv_set==0&&!mesh.legacy_base_transform;
    if ((!mesh.lighting_shader_type&&!legacy) || mesh.texture_paths.empty()) return std::nullopt;
    return normalise_texture_path(mesh.texture_paths.front());
}

DdsImage parse_dds(Bytes bytes, const Limits& limits) {
    bound_file(bytes, limits);
    Reader r(bytes);
    if (r.u32() != fourcc('D','D','S',' ')) fail("DDS magic mismatch");
    if (r.u32() != 124) fail("DDS header size must be 124");
    const auto flags = r.u32();
    DdsImage image;
    image.height = r.u32(); image.width = r.u32();
    const auto pitch = r.u32(), depth = r.u32(), mip_count = r.u32();
    image.mip_count = mip_count ? mip_count : 1;
    if (!image.width || !image.height) fail("zero-sized DDS texture");
    bounded_count(image.width, limits.max_texture_dimension, "DDS width");
    bounded_count(image.height, limits.max_texture_dimension, "DDS height");
    const auto maxmips = std::uint32_t(std::bit_width(std::max(image.width,image.height)));
    if (image.mip_count > maxmips) fail("DDS mip count exceeds complete mip chain");
    r.skip(44);
    if (r.u32() != 32) fail("DDS pixel format structure size must be 32");
    const auto pixflags = r.u32(), fcc = r.u32();
    const auto bpp = r.u32(), red = r.u32(), green = r.u32(), blue = r.u32(), alpha = r.u32();
    (void)r.u32(); // caps; readers should not depend on texture caps being set
    const auto caps2 = r.u32();
    r.skip(12);
    constexpr std::uint32_t cube_cap = 0x200u, all_faces = 0xfc00u, volume_cap = 0x200000u;
    if ((caps2 & volume_cap) || depth>1) fail("DDS volume textures are not implemented");
    constexpr std::uint32_t ddpf_fourcc=4, ddpf_rgb=0x40;
    if ((pixflags & ddpf_fourcc) && fcc==fourcc('D','X','1','0')) {
        image.dx10_header=true;
        const auto code=r.u32(), dimension=r.u32(), misc=r.u32(), array_size=r.u32(), misc2=r.u32();
        if (dimension!=3) fail("DDS DX10 resource is not a 2D texture");
        if (!array_size) fail("DDS DX10 array size must be nonzero");
        image.array_size=array_size;
        image.faces=(misc&4u)?6:1;
        image.alpha_mode=misc2&7u;
        if (image.alpha_mode>4 || (misc2&~7u)) fail("DDS invalid alpha-mode metadata");
        if (image.faces==1 && (caps2 & cube_cap)) fail("DDS cube header mismatch");
        set_dxgi(image,code);
    } else {
        if (caps2&cube_cap) {
            if ((caps2&all_faces)!=all_faces) fail("DDS partial legacy cubemap not implemented");
            image.faces=6;
        } else if (caps2&all_faces) fail("DDS cube-face flags without cube flag");
        if (pixflags&ddpf_fourcc) {
            switch(fcc) {
            case fourcc('D','X','T','1'): image.format=DdsFormat::bc1;break;
            case fourcc('D','X','T','2'): image.alpha_mode=2; [[fallthrough]];
            case fourcc('D','X','T','3'): image.format=DdsFormat::bc2;break;
            case fourcc('D','X','T','4'): image.alpha_mode=2; [[fallthrough]];
            case fourcc('D','X','T','5'): image.format=DdsFormat::bc3;break;
            case fourcc('A','T','I','1'): case fourcc('B','C','4','U'):image.format=DdsFormat::bc4_unorm;break;
            case fourcc('B','C','4','S'):image.format=DdsFormat::bc4_snorm;break;
            case fourcc('A','T','I','2'): case fourcc('B','C','5','U'):image.format=DdsFormat::bc5_unorm;break;
            case fourcc('B','C','5','S'):image.format=DdsFormat::bc5_snorm;break;
            default:fail("unsupported legacy DDS FourCC");
            }
        } else if (pixflags & ddpf_rgb) {
            image.format=DdsFormat::rgb_masked;
            image.bits_per_pixel=bpp;
            image.red_mask=red;image.green_mask=green;image.blue_mask=blue;image.alpha_mask=(pixflags&1u)?alpha:0;
            if ((pixflags&1u) && !alpha) fail("legacy DDS alpha flag without mask");
        } else fail("unsupported legacy DDS pixel layout");
    }
    if (image.faces == 6 && image.width != image.height) fail("DDS cubemap faces must be square");
    if (image.format==DdsFormat::rgb_masked) validate_masks(image);
    const auto nsub = mul(mul(image.array_size,image.faces),image.mip_count);
    bounded_count(nsub,limits.max_subresources,"DDS subresource count");
    image.data_offset=r.pos();
    image.subresources.reserve(nsub);
    const auto bytes_per_block=block_bytes(image.format);
    const auto pixel_bytes=image.bits_per_pixel/8;
    if (!bytes_per_block && !pixel_bytes) fail("unsupported DDS byte layout");
    // DDS uncompressed pitch fields are inconsistent across writers. Admit
    // only tight byte rows or legacy DWORD-aligned rows, never arbitrary pitch.
    bool aligned_rows=false;
    const auto tight_top=mul(image.width,pixel_bytes);
    if (!bytes_per_block && (flags&8u) && pitch) {
        const auto aligned_top=add(tight_top,3)&~std::size_t(3);
        if (pitch==aligned_top && pitch!=tight_top) aligned_rows=true;
        else if(pitch!=tight_top) fail("unsupported DDS row padding");
        else if(!image.dx10_header && image.mip_count>1 && image.bits_per_pixel<32 && aligned_top==tight_top) {
            // Top row happens to be aligned; distinguish exact total lengths.
            std::size_t tight=0, pad=0;
            auto w=image.width,h=image.height;
            for(std::uint32_t l=0;l<image.mip_count;++l){
                const auto row=mul(w,pixel_bytes);
                tight=add(tight,mul(row,h));pad=add(pad,mul(add(row,3)&~std::size_t(3),h));
                w=std::max(1u,w/2);h=std::max(1u,h/2);
            }
            const auto surfaces=mul(image.array_size,image.faces);
            const auto remaining=bytes.size()-image.data_offset;
            if(mul(pad,surfaces)==remaining && mul(tight,surfaces)!=remaining) aligned_rows=true;
        }
    }
    auto pos=image.data_offset;
    for (std::uint32_t layer=0;layer<image.array_size;++layer)
        for (std::uint32_t face=0;face<image.faces;++face) {
            auto w=image.width,h=image.height;
            for (std::uint32_t level=0;level<image.mip_count;++level) {
                const auto row=bytes_per_block?mul((std::size_t(w)+3)/4,bytes_per_block):
                    (aligned_rows?(add(mul(w,pixel_bytes),3)&~std::size_t(3)):mul(w,pixel_bytes));
                const auto rows=bytes_per_block?(std::size_t(h)+3)/4:std::size_t(h);
                const auto size=mul(row,rows),end=add(pos,size);
                if(end>bytes.size())fail("truncated DDS subresource");
                image.subresources.push_back({layer,face,level,w,h,pos,size,row});
                pos=end;w=std::max(1u,w/2);h=std::max(1u,h/2);
            }
        }
    image.data_end=pos;
    return image;
}

std::vector<std::uint8_t> decode_dds_rgba8(Bytes bytes, const DdsImage& image,
                                           std::size_t subresource, const Limits& limits) {
    // Metadata is public/mutable; revalidate actual file before dereferencing any ranges.
    const auto checked=parse_dds(bytes,limits);
    if(subresource>=image.subresources.size() || subresource>=checked.subresources.size())
        fail("DDS subresource index outside table");
    const auto& s=checked.subresources[subresource]; const auto& supplied=image.subresources[subresource];
    if(image.format!=checked.format || image.dxgi_format!=checked.dxgi_format ||
       image.width!=checked.width || image.height!=checked.height || supplied.offset!=s.offset ||
       supplied.size!=s.size || supplied.width!=s.width || supplied.height!=s.height ||
       supplied.row_pitch!=s.row_pitch) fail("supplied DDS metadata does not match input");
    switch(checked.format) {
    case DdsFormat::bc4_snorm:case DdsFormat::bc5_snorm:case DdsFormat::bc6h_ufloat:case DdsFormat::bc6h_sfloat:case DdsFormat::bc7:
        fail("DDS format is metadata-only; CPU decoding not implemented");
    default:break;
    }
    const auto size=mul(mul(s.width,s.height),4);
    bounded_count(size,limits.max_decoded_bytes,"decoded RGBA8 bytes");
    std::vector<std::uint8_t> out(size);
    const auto src=bytes.subspan(s.offset,s.size);
    auto write=[&](std::uint32_t x,std::uint32_t y,const Rgba& c) {
        if(x>=s.width || y>=s.height)return;
        const auto offset=(std::size_t(y)*s.width+x)*4;
        std::copy(c.begin(),c.end(),out.begin()+static_cast<std::ptrdiff_t>(offset));
    };
    const auto bpb=block_bytes(checked.format);
    if(!bpb) {
        const auto pixelbytes=checked.bits_per_pixel/8;
        for(std::uint32_t y=0;y<s.height;++y) for(std::uint32_t x=0;x<s.width;++x) {
            const auto pix=src.subspan(std::size_t(y)*s.row_pitch+std::size_t(x)*pixelbytes,pixelbytes);
            Rgba c{};
            if(checked.format==DdsFormat::rgba8) c={pix[0],pix[1],pix[2],pix[3]};
            else if(checked.format==DdsFormat::bgra8 || checked.format==DdsFormat::bgrx8)
                c={pix[2],pix[1],pix[0],checked.format==DdsFormat::bgrx8?std::uint8_t(255):pix[3]};
            else {
                std::uint32_t val=0;
                for(std::size_t i=0;i<pix.size();++i)val|=std::uint32_t(pix[i])<<(8*i);
                c={channel(val,checked.red_mask,0),channel(val,checked.green_mask,0),
                   channel(val,checked.blue_mask,0),channel(val,checked.alpha_mask,255)};
            }
            write(x,y,c);
        }
        return out;
    }
    const auto bx=std::uint32_t((std::size_t(s.width)+3)/4),by=std::uint32_t((std::size_t(s.height)+3)/4);
    for(std::uint32_t y=0;y<by;++y) for(std::uint32_t x=0;x<bx;++x) {
        auto block=src.subspan(std::size_t(y)*s.row_pitch+std::size_t(x)*bpb,bpb);
        std::array<Rgba,16> pixels{};
        switch(checked.format) {
        case DdsFormat::bc1:pixels=decode_color_block(block,false);break;
        case DdsFormat::bc2:
            pixels=decode_color_block(block.subspan(8),true);
            for(unsigned i=0;i!=16;++i)pixels[i][3]=std::uint8_t(((block[i/2]>>((i&1)*4))&15u)*17u);
            break;
        case DdsFormat::bc3:{
            pixels=decode_color_block(block.subspan(8),true);
            auto alpha=decode_bc_alpha(block.first(8));
            for(unsigned i=0;i!=16;++i)pixels[i][3]=alpha[i];
            break;}
        case DdsFormat::bc4_unorm:{
            auto red=decode_bc_alpha(block);
            for(unsigned i=0;i!=16;++i)pixels[i]={red[i],0,0,255};
            break;}
        case DdsFormat::bc5_unorm:{
            auto red=decode_bc_alpha(block.first(8)),green=decode_bc_alpha(block.subspan(8));
            for(unsigned i=0;i!=16;++i)pixels[i]={red[i],green[i],0,255};
            break;}
        default:fail("unsupported DDS decoding");
        }
        for(unsigned j=0;j!=16;++j)write(x*4+j%4,y*4+j/4,pixels[j]);
    }
    return out;
}

namespace {
// Minimal original fixture writer. It serializes explicitly little endian and
// is not derived from any game file.
class Writer {
public:
    std::vector<std::uint8_t> bytes;
    void u8(std::uint8_t v){bytes.push_back(v);}
    void u16(std::uint16_t v){u8(std::uint8_t(v));u8(std::uint8_t(v>>8));}
    void u32(std::uint32_t v){u16(std::uint16_t(v));u16(std::uint16_t(v>>16));}
    void i32(std::int32_t v){u32(std::bit_cast<std::uint32_t>(v));}
    void u64(std::uint64_t v){u32(std::uint32_t(v));u32(std::uint32_t(v>>32));}
    void f(float v){u32(std::bit_cast<std::uint32_t>(v));}
    void str(std::string_view v){bytes.insert(bytes.end(),v.begin(),v.end());}
    void s(std::string_view v){u32(std::uint32_t(v.size()));str(v);}
    void export_empty(){u8(1);u8(0);}
    void vec(float x,float y,float z){f(x);f(y);f(z);}
    void buf(const Writer& other){bytes.insert(bytes.end(),other.bytes.begin(),other.bytes.end());}
};
void av_fixture(Writer& w, std::uint32_t name, float x=0, float y=0, float z=0) {
    w.u32(name);w.u32(0);w.i32(-1);w.u32(0x8000e);
    w.vec(x,y,z);
    for(int i=0;i!=9;++i)w.f((i%4)==0?1.0f:0.0f);
    w.f(1);w.i32(-1);
}
void obl_net_fixture(Writer& w,std::string_view name){w.s(name);w.u32(0);w.i32(-1);}
void obl_av_fixture(Writer& w,std::string_view name,std::int32_t property=-1) {
    obl_net_fixture(w,name);w.u16(0x000e);w.vec(0,0,0);
    for(int i=0;i<9;++i)w.f(i%4==0?1.f:0.f);
    w.f(1);w.u32(property>=0?1:0);if(property>=0)w.i32(property);w.i32(-1);
}
std::vector<std::uint8_t> obl_file_fixture(const std::vector<std::pair<std::string_view,const Writer*>>& blocks) {
    // TES IV uses a type table followed directly by sequential blocks; no
    // serialized block size or indexed strings. Fixture type names are unique.
    Writer out;out.str(obl_line);out.u32(0x14000005);out.u8(1);out.u32(11);
    out.u32(std::uint32_t(blocks.size()));out.u32(11);out.export_empty();out.export_empty();out.export_empty();
    out.u16(std::uint16_t(blocks.size()));for(auto& block:blocks)out.s(block.first);
    for(std::size_t i=0;i<blocks.size();++i)out.u16(std::uint16_t(i));
    out.u32(0);
    for(auto& block:blocks)out.buf(*block.second);
    out.u32(1);out.i32(0);return std::move(out.bytes);
}
} // namespace

std::vector<std::uint8_t> make_test_nif(bool special_edition) {
    // A single technical triangle in the native XY/Z-up basis, with a root
    // and one shape so scene-graph resolution is exercised on every probe.
    // On the engine's Y-up frame it is a vertical triangle at z=0.
    Writer node,shape,data,shader,tex;
    av_fixture(node,0);
    node.u32(1);node.i32(1);node.u32(0);
    av_fixture(shape,1);
    const std::int32_t shader_ref=special_edition?2:3;
    if(special_edition) {
        shape.vec(0,0,1);shape.f(2);shape.i32(-1);shape.i32(shader_ref);shape.i32(-1);
        // 16-byte full float position, half UV (4), byte normal (4),
        // and byte RGBA color (4): stride 28. Descriptor offsets are words.
        const std::uint64_t descriptor=7ull|(4ull<<8)|(5ull<<16)|(6ull<<24)|(0x42bull<<44);
        shape.u64(descriptor);shape.u16(1);shape.u16(3);shape.u32(3*28+6);
        for(int i=0;i!=3;++i) {
            shape.vec(i==0?-1.0f:(i==1?1.0f:0.0f),0,i==2?2.0f:0.0f);
            shape.u32(0);shape.u16(i==1?0x3c00:0);shape.u16(i==2?0x3c00:0);
            shape.u8(128);shape.u8(0);shape.u8(128);shape.u8(128);
            shape.u8(i==0?255:24);shape.u8(i==1?255:24);shape.u8(i==2?255:24);shape.u8(255);
        }
        shape.u16(0);shape.u16(1);shape.u16(2);shape.u32(0);
    } else {
        shape.i32(2);shape.i32(-1);shape.u32(0);shape.i32(-1);shape.u8(0);shape.i32(shader_ref);shape.i32(-1);
        data.i32(0);data.u16(3);data.u8(0);data.u8(0);data.u8(1);
        data.vec(-1,0,0);data.vec(1,0,0);data.vec(0,0,2);
        data.u16(1);data.u32(0);data.u8(1);
        for(int i=0;i!=3;++i)data.vec(0,-1,0);
        data.vec(0,0,1);data.f(2);data.u8(1);
        for(int i=0;i!=3;++i){data.f(i==0?1:.1f);data.f(i==1?1:.1f);data.f(i==2?1:.1f);data.f(1);}
        data.f(0);data.f(0);data.f(1);data.f(0);data.f(0);data.f(1);
        data.u16(0x4000);data.i32(-1);data.u16(1);data.u32(3);data.u8(1);
        data.u16(0);data.u16(1);data.u16(2);data.u16(0);
    }
    // BSLightingShaderProperty common header and all fields for default shader
    // type 0 on both Skyrim streams.
    shader.u32(0);shader.u32(0xffffffffu);shader.u32(0);shader.i32(-1);
    shader.u32(0x82400301u);shader.u32(0x8021u);
    shader.f(0);shader.f(0);shader.f(1);shader.f(1);
    shader.i32(shader_ref+1);
    shader.vec(0,0,0);shader.f(1);shader.u32(3);shader.f(1);shader.f(0);shader.f(80);
    shader.vec(1,1,1);shader.f(1);shader.f(.3f);shader.f(2);
    tex.u32(2);tex.s("textures/technical_fixture.dds");tex.s("");
    std::vector<std::pair<std::string_view,const Writer*>> blocks={{"NiNode",&node},
        {special_edition?"BSTriShape":"NiTriShape",&shape}};
    if(!special_edition)blocks.push_back({"NiTriShapeData",&data});
    blocks.push_back({"BSLightingShaderProperty",&shader});
    blocks.push_back({"BSShaderTextureSet",&tex});
    Writer out;
    out.str("Gamebryo File Format, Version 20.2.0.7\n");
    out.u32(0x14020007);out.u8(1);out.u32(12);out.u32(std::uint32_t(blocks.size()));
    out.u32(special_edition?100:83);out.export_empty();out.export_empty();out.export_empty();
    out.u16(std::uint16_t(blocks.size()));
    for(const auto& block:blocks)out.s(block.first);
    for(std::size_t i=0;i!=blocks.size();++i)out.u16(std::uint16_t(i));
    for(const auto& block:blocks)out.u32(std::uint32_t(block.second->bytes.size()));
    out.u32(2);out.u32(18);out.s("Synthetic Root");out.s("Technical Triangle");out.u32(0);
    for(const auto& block:blocks)out.buf(*block.second);
    out.u32(1);out.i32(0);
    return std::move(out.bytes);
}

std::vector<std::uint8_t> make_oblivion_test_nif(bool strips) {
    Writer root,shape,data,texture,source;
    obl_av_fixture(root,"Oblivion Technical Root");root.u32(1);root.i32(1);root.u32(0);
    obl_av_fixture(shape,"Oblivion Technical Shape",3);shape.i32(2);shape.i32(-1);shape.u8(0);
    const auto n=std::uint16_t(strips?4:3);
    data.i32(0);data.u16(n);data.u8(0);data.u8(0);data.u8(1);
    if(strips){data.vec(-1,0,0);data.vec(1,0,0);data.vec(-1,0,2);data.vec(1,0,2);}
    else {data.vec(-1,0,0);data.vec(1,0,0);data.vec(0,0,2);}
    data.u16(1);data.u8(1);for(std::uint16_t i=0;i<n;++i)data.vec(0,-1,0);
    data.vec(0,0,1);data.f(2);data.u8(1);
    for(std::uint16_t i=0;i<n;++i){data.f(i==0?1.f:.25f);data.f(i==1?1.f:.25f);data.f(i>=2?1.f:.25f);data.f(1);}
    data.f(0);data.f(0);data.f(1);data.f(0);data.f(0);data.f(1);if(strips){data.f(1);data.f(1);}
    data.u16(0x4000);data.i32(-1);data.u16(strips?2:1);
    if(strips){data.u16(1);data.u16(4);data.u8(1);for(std::uint16_t i=0;i<4;++i)data.u16(i);}
    else {data.u32(3);data.u8(1);data.u16(0);data.u16(1);data.u16(2);data.u16(0);}
    obl_net_fixture(texture,"Legacy Base Texture");texture.u32(2);texture.u32(7);
    texture.u8(1);texture.i32(4);texture.u32(3);texture.u32(2);texture.u32(0);texture.u8(0);
    for(int i=0;i<6;++i)texture.u8(0);
    texture.u32(0); // dark/detail/gloss/glow/bump/decal, shader map count
    obl_net_fixture(source,"Legacy External DDS");source.u8(1);source.s("textures/technical_fixture.dds");source.i32(-1);
    source.u32(0);source.u32(1);source.u32(0);source.u8(1);source.u8(1);
    return obl_file_fixture({{"NiNode",&root},{strips?"NiTriStrips":"NiTriShape",&shape},
        {strips?"NiTriStripsData":"NiTriShapeData",&data},{"NiTexturingProperty",&texture},{"NiSourceTexture",&source}});
}

std::vector<std::uint8_t> make_test_dds() {
    Writer w;
    w.u32(fourcc('D','D','S',' '));w.u32(124);w.u32(0x81007);
    w.u32(4);w.u32(4);w.u32(8);w.u32(0);w.u32(1);
    for(int i=0;i!=11;++i)w.u32(0);
    w.u32(32);w.u32(4);w.u32(fourcc('D','X','T','1'));
    for(int i=0;i!=5;++i)w.u32(0);
    w.u32(0x1000);for(int i=0;i!=4;++i)w.u32(0);
    w.u16(0xf800);w.u16(0x07e0);w.u32(0xe4e4e4e4);
    return std::move(w.bytes);
}

std::vector<std::uint8_t> make_rgba8_dds(std::uint32_t width,std::uint32_t height,
                                         Bytes rgba,bool srgb,const Limits& limits) {
    if(!width||!height)fail("zero-sized DDS texture writer input");
    bounded_count(width,limits.max_texture_dimension,"DDS writer width");
    bounded_count(height,limits.max_texture_dimension,"DDS writer height");
    const auto row=mul(width,4),size=mul(row,height);
    if(row>std::numeric_limits<std::uint32_t>::max()||rgba.size()!=size)
        fail("DDS writer input is not tight RGBA8 rows");
    bounded_count(size,limits.max_decoded_bytes,"DDS writer RGBA8 bytes");
    bounded_count(add(148,size),limits.max_file_bytes,"DDS writer output bytes");
    Writer w;w.bytes.reserve(add(148,size));
    w.u32(fourcc('D','D','S',' '));w.u32(124);w.u32(0x100f);
    w.u32(height);w.u32(width);w.u32(std::uint32_t(row));w.u32(0);w.u32(1);
    for(int i=0;i!=11;++i)w.u32(0);
    w.u32(32);w.u32(4);w.u32(fourcc('D','X','1','0'));
    for(int i=0;i!=5;++i)w.u32(0);
    w.u32(0x1000);for(int i=0;i!=4;++i)w.u32(0);
    w.u32(srgb?29:28); // DXGI R8G8B8A8_UNORM[_SRGB]
    w.u32(3);w.u32(0);w.u32(1);w.u32(1); // 2D, no cube, one layer, straight alpha
    w.bytes.insert(w.bytes.end(),rgba.begin(),rgba.end());
    return std::move(w.bytes);
}

std::vector<std::uint8_t> make_technical_texture_dds() {
    constexpr std::uint32_t width=256,height=256;
    std::vector<std::uint8_t> rgba(std::size_t(width)*height*4);
    for(std::uint32_t y=0;y<height;++y)for(std::uint32_t x=0;x<width;++x) {
        const auto i=(std::size_t(y)*width+x)*4;
        rgba[i+0]=std::uint8_t(x);rgba[i+1]=std::uint8_t(y);
        rgba[i+2]=((x/32+y/32)&1)?208:48;rgba[i+3]=255;
    }
    return make_rgba8_dds(width,height,rgba,true);
}

namespace {
// Small authored parametric geometry used only to exercise import, placement,
// depth/lighting and articulation. It is not a reconstruction of game art.
struct TechnicalGeometry {
    std::vector<sky::Vertex> vertices;
    std::vector<std::uint32_t> indices;
};
struct Profile {
    float y,rx,rz,x,z;
    sky::Vec3 rgb;
};
float noise(std::uint32_t seed,std::uint32_t ring,std::uint32_t sector) {
    auto n=seed*0x85ebca6bu+ring*0xc2b2ae35u+sector*0x27d4eb2fu;
    n^=n>>16;n*=0x7feb352du;n^=n>>15;n*=0x846ca68bu;n^=n>>16;
    return float(n&0xffffu)/32767.5f-1.f;
}
sky::Vec3 varied_rgb(sky::Vec3 c,float d) {
    return {std::clamp(c.x+d,0.f,1.f),std::clamp(c.y+d,0.f,1.f),std::clamp(c.z+d,0.f,1.f)};
}
void add_profile(TechnicalGeometry& out,std::span<const Profile> profile,std::uint32_t sectors,
                 std::uint32_t seed,float radial_jitter=0,float height_jitter=0,float color_jitter=0) {
    if(profile.size()<2||sectors<3||sectors>64)fail("invalid technical ring profile");
    const auto base=std::uint32_t(out.vertices.size());
    for(std::size_t k=0;k<profile.size();++k) {
        const auto& p=profile[k];
        if(p.rx<=0||p.rz<=0||(k&&p.y<=profile[k-1].y))fail("invalid technical profile dimensions");
        for(std::uint32_t i=0;i<sectors;++i) {
            const float a=2.f*std::numbers::pi_v<float>*float(i)/float(sectors);
            const float r=1.f+radial_jitter*(.65f*noise(seed,0,i)+.35f*noise(seed,std::uint32_t(k),i));
            const float y=p.y+(k&&k+1<profile.size()?height_jitter*noise(seed+7,std::uint32_t(k),i):0.f);
            auto c=varied_rgb(p.rgb,color_jitter*noise(seed+31,std::uint32_t(k),i));
            out.vertices.push_back({{p.x+r*p.rx*std::cos(a),y,p.z+r*p.rz*std::sin(a)},c,{0,0,0}});
        }
    }
    auto tri=[&](std::uint32_t a,std::uint32_t b,std::uint32_t c){out.indices.insert(out.indices.end(),{a,b,c});};
    for(std::uint32_t k=0;k+1<profile.size();++k)for(std::uint32_t i=0;i<sectors;++i) {
        const auto a=base+k*sectors+i,b=base+k*sectors+(i+1)%sectors;
        const auto c=a+sectors,d=b+sectors;
        tri(a,c,d);tri(a,d,b);
    }
    const auto bottom=std::uint32_t(out.vertices.size());
    out.vertices.push_back({{profile.front().x,profile.front().y,profile.front().z},profile.front().rgb,{0,0,0}});
    const auto top=std::uint32_t(out.vertices.size());
    out.vertices.push_back({{profile.back().x,profile.back().y,profile.back().z},profile.back().rgb,{0,0,0}});
    const auto last=base+std::uint32_t(profile.size()-1)*sectors;
    for(std::uint32_t i=0;i<sectors;++i) {
        const auto n=(i+1)%sectors;
        tri(bottom,base+i,base+n);tri(top,last+n,last+i);
    }
}
void normals(TechnicalGeometry& g) {
    std::vector<D3> area(g.vertices.size());
    for(std::size_t j=0;j<g.indices.size();j+=3) {
        const auto a=g.indices[j],b=g.indices[j+1],c=g.indices[j+2];
        const auto n=cross(difference(g.vertices[b].position,g.vertices[a].position),
                           difference(g.vertices[c].position,g.vertices[a].position));
        if(dot(n,n)==0)fail("degenerate technical fixture triangle");
        for(auto i:{a,b,c})for(std::size_t k=0;k<3;++k)area[i][k]+=n[k];
    }
    for(std::size_t i=0;i<g.vertices.size();++i) {
        g.vertices[i].normal=direction(area[i]);
        if(zero_normal(g.vertices[i].normal))fail("undefined technical fixture normal");
    }
}
TechnicalGeometry boulder() {
    TechnicalGeometry g;
    const std::array<Profile,5> p{{
        {0,.45f,.40f,-.08f,0,{.32f,.37f,.31f}},
        {.16f,.74f,.60f,-.05f,.04f,{.38f,.42f,.38f}},
        {.58f,.78f,.62f,.02f,0,{.45f,.46f,.43f}},
        {.96f,.53f,.45f,.09f,-.07f,{.49f,.50f,.46f}},
        {1.19f,.17f,.20f,.02f,-.04f,{.53f,.53f,.50f}}}};
    add_profile(g,p,16,19,.23f,.08f,.055f);
    return g;
}
TechnicalGeometry conifer() {
    TechnicalGeometry g;
    const std::array<Profile,5> trunk{{
        {0,.24f,.21f,0,0,{.33f,.21f,.13f}},
        {.35f,.17f,.16f,.02f,.01f,{.38f,.27f,.17f}},
        {1.8f,.14f,.12f,-.025f,.02f,{.40f,.29f,.19f}},
        {4.0f,.08f,.075f,.05f,-.025f,{.43f,.31f,.20f}},
        {6.1f,.025f,.025f,.02f,.025f,{.47f,.35f,.23f}}}};
    add_profile(g,trunk,12,53,.13f,.025f,.045f);
    // Overlapping irregular branch-crown profiles with asymmetric tips and
    // varying color from shaded undersides to light outer branch surfaces.
    constexpr std::array<float,4> levels{.90f,1.95f,3.03f,4.18f};
    constexpr std::array<float,4> radius{1.62f,1.32f,1.00f,.69f};
    constexpr std::array<float,4> height{2.1f,2.0f,1.90f,2.27f};
    for(std::uint32_t i=0;i<4;++i) {
        const float y=levels[i],r=radius[i],h=height[i],x=.12f*noise(91,i,0),z=.12f*noise(91,i,1);
        const float shade=.013f*float(i);
        const std::array<Profile,5> crown{{
            {y,r*.61f,r*.54f,x,z,{.075f+shade,.175f+shade,.085f+shade}},
            {y+.22f,r,r*.91f,x,z,{.11f+shade,.27f+shade,.125f+shade}},
            {y+h*.30f,r*.78f,r*.73f,x+.06f,z-.03f,{.15f+shade,.34f+shade,.145f+shade}},
            {y+h*.68f,r*.40f,r*.37f,x-.03f,z+.04f,{.17f+shade,.39f+shade,.17f+shade}},
            {y+h,r*.045f,r*.04f,x+.025f,z,{.20f+shade,.42f+shade,.19f+shade}}}};
        add_profile(g,crown,18,101+i*29,.21f,.09f,.035f);
    }
    return g;
}
TechnicalGeometry shrub() {
    TechnicalGeometry g;
    constexpr std::array<float,4> xs{-.25f,.24f,.04f,-.04f},zs{.08f,-.09f,.24f,-.23f};
    for(std::uint32_t i=0;i<4;++i) {
        const float h=.59f+.18f*float(i%2),x=xs[i],z=zs[i],r=.25f+.04f*float(i%2);
        const std::array<Profile,4> p{{
            {0,r*.36f,r*.34f,x*.8f,z*.8f,{.17f,.24f,.09f}},
            {h*.28f,r,r*.87f,x,z,{.20f,.36f,.11f}},
            {h*.72f,r*.83f,r*.75f,x+.045f,z-.02f,{.27f,.46f,.13f}},
            {h,r*.17f,r*.14f,x-.025f,z,{.34f,.49f,.16f}}}};
        add_profile(g,p,10,321+i*11,.14f,.035f,.055f);
    }
    return g;
}

TechnicalGeometry avatar_torso() {
    TechnicalGeometry g;
    // Practical reference silhouette: hip, waist, ribcage, shoulders and neck.
    const std::array<Profile,9> p{{
        {0,.155f,.105f,0,.005f,{.15f,.19f,.22f}},
        {.07f,.174f,.11f,0,.005f,{.18f,.22f,.24f}},
        {.11f,.175f,.112f,0,0,{.31f,.29f,.22f}}, // narrow belt separates torso/legs in the pose test
        {.145f,.16f,.108f,0,0,{.17f,.24f,.28f}},
        {.26f,.173f,.115f,0,0,{.20f,.34f,.39f}},
        {.425f,.211f,.131f,0,0,{.21f,.38f,.43f}},
        {.50f,.224f,.116f,0,.005f,{.24f,.40f,.44f}},
        {.563f,.137f,.092f,0,0,{.22f,.32f,.35f}},
        {.62f,.067f,.064f,0,0,{.24f,.29f,.31f}}}};
    add_profile(g,p,20,401,0,0,.008f);
    return g;
}
TechnicalGeometry avatar_head() {
    TechnicalGeometry g;
    const std::array<Profile,8> p{{
        {0,.058f,.05f,0,0,{.66f,.50f,.37f}},
        {.045f,.061f,.055f,0,0,{.70f,.55f,.42f}},
        {.075f,.077f,.082f,0,-.013f,{.76f,.61f,.48f}},
        {.13f,.106f,.097f,0,-.013f,{.77f,.63f,.50f}},
        {.205f,.113f,.102f,0,-.004f,{.75f,.61f,.49f}},
        {.258f,.098f,.088f,0,.006f,{.70f,.57f,.44f}},
        {.296f,.061f,.058f,0,.008f,{.66f,.52f,.40f}},
        {.31f,.025f,.027f,0,.007f,{.65f,.51f,.39f}}}};
    add_profile(g,p,20,409,0,0,.006f);
    return g;
}
TechnicalGeometry avatar_upper_arm() {
    TechnicalGeometry g;
    const std::array<Profile,5> p{{
        {-.325f,.058f,.056f,0,0,{.16f,.25f,.30f}},
        {-.275f,.06f,.06f,0,0,{.18f,.32f,.36f}},
        {-.148f,.074f,.069f,0,0,{.21f,.37f,.41f}},
        {-.025f,.087f,.079f,0,.003f,{.24f,.40f,.45f}},
        {.037f,.055f,.054f,0,0,{.23f,.38f,.42f}}}};
    add_profile(g,p,14,419,0,0,.006f);
    return g;
}
TechnicalGeometry avatar_lower_arm() {
    TechnicalGeometry g;
    // Hand volume is rigidly fused into the forearm proxy; no finger rig.
    const std::array<Profile,7> p{{
        {-.342f,.032f,.037f,0,-.007f,{.76f,.61f,.49f}},
        {-.302f,.046f,.044f,0,-.009f,{.75f,.59f,.46f}},
        {-.253f,.041f,.039f,0,0,{.70f,.54f,.42f}},
        {-.231f,.044f,.042f,0,0,{.15f,.23f,.27f}},
        {-.18f,.054f,.053f,0,0,{.18f,.30f,.34f}},
        {-.052f,.066f,.065f,0,0,{.21f,.35f,.39f}},
        {.029f,.054f,.053f,0,0,{.19f,.30f,.34f}}}};
    add_profile(g,p,14,431,0,0,.006f);
    return g;
}
TechnicalGeometry avatar_thigh() {
    TechnicalGeometry g;
    const std::array<Profile,6> p{{
        {-.453f,.068f,.063f,0,0,{.19f,.24f,.28f}},
        {-.385f,.072f,.067f,0,0,{.20f,.27f,.30f}},
        {-.26f,.089f,.078f,0,0,{.23f,.30f,.34f}},
        {-.115f,.098f,.089f,0,0,{.24f,.32f,.35f}},
        {-.031f,.100f,.095f,0,0,{.22f,.28f,.32f}},
        {.025f,.085f,.087f,0,0,{.19f,.25f,.29f}}}};
    add_profile(g,p,16,443,0,0,.006f);
    return g;
}
TechnicalGeometry avatar_shin() {
    TechnicalGeometry g;
    // At rest the sole is 0.90 m below the hip (-.43-.47); the toe extends
    // along the renderer's forward axis (-Z). The ankle and foot share a part.
    const std::array<Profile,8> p{{
        {-.47f,.071f,.139f,0,-.063f,{.105f,.125f,.14f}},
        {-.437f,.076f,.145f,0,-.065f,{.18f,.20f,.21f}},
        {-.394f,.068f,.115f,0,-.045f,{.21f,.23f,.24f}},
        {-.344f,.054f,.064f,0,-.01f,{.18f,.22f,.25f}},
        {-.265f,.055f,.061f,0,0,{.19f,.27f,.30f}},
        {-.125f,.072f,.073f,0,.004f,{.22f,.30f,.33f}},
        {-.037f,.068f,.063f,0,0,{.19f,.26f,.29f}},
        {.026f,.061f,.060f,0,0,{.18f,.24f,.28f}}}};
    add_profile(g,p,16,457,0,0,.006f);
    return g;
}

// Encode the generated metres/Y-up proxy into actual TES IV stream-11
// NiTriShape/NiTriShapeData bytes. The loader independently decodes them;
// no direct geometry shortcut is used by the integration path.
std::vector<std::uint8_t> encode_technical_nif(TechnicalGeometry g,std::string_view name) {
    if(g.vertices.empty()||g.vertices.size()>65535||g.indices.empty()||g.indices.size()%3||g.indices.size()/3>65535)
        fail("technical fixture vertex/triangle count");
    normals(g);
    const float u=technical_mesh_units_per_meter;
    sky::Vec3 lo=g.vertices.front().position,hi=lo;
    for(const auto& v:g.vertices) {
        lo.x=std::min(lo.x,v.position.x);lo.y=std::min(lo.y,v.position.y);lo.z=std::min(lo.z,v.position.z);
        hi.x=std::max(hi.x,v.position.x);hi.y=std::max(hi.y,v.position.y);hi.z=std::max(hi.z,v.position.z);
    }
    const sky::Vec3 center{(lo.x+hi.x)*.5f,(lo.y+hi.y)*.5f,(lo.z+hi.z)*.5f};
    float radius=0;
    for(const auto& v:g.vertices)radius=std::max(radius,std::hypot(v.position.x-center.x,v.position.y-center.y,v.position.z-center.z));
    Writer node,shape,data;obl_av_fixture(node,"Technical Root");node.u32(1);node.i32(1);node.u32(0);
    obl_av_fixture(shape,name);shape.i32(2);shape.i32(-1);shape.u8(0); // data, skin, no shader
    data.i32(0);data.u16(std::uint16_t(g.vertices.size()));data.u8(0);data.u8(0);data.u8(1);
    for(const auto& v:g.vertices)data.vec(v.position.x*u,-v.position.z*u,v.position.y*u);
    data.u16(0);data.u8(1); // no UV, source normals
    for(const auto& v:g.vertices)data.vec(v.normal.x,-v.normal.z,v.normal.y);
    data.vec(center.x*u,-center.z*u,center.y*u);data.f(radius*u);data.u8(1);
    for(const auto& v:g.vertices){data.f(v.color.x);data.f(v.color.y);data.f(v.color.z);data.f(1);}
    data.u16(0x4000);data.i32(-1);data.u16(std::uint16_t(g.indices.size()/3));data.u32(std::uint32_t(g.indices.size()));data.u8(1);
    for(auto i:g.indices){if(i>=g.vertices.size())fail("technical fixture index range");data.u16(std::uint16_t(i));}
    data.u16(0);return obl_file_fixture({{"NiNode",&node},{"NiTriShape",&shape},{"NiTriShapeData",&data}});
}
} // namespace

std::vector<std::uint8_t> make_technical_mesh_nif(TechnicalMesh kind) {
    switch(kind) {
    case TechnicalMesh::boulder:return encode_technical_nif(boulder(),"Technical Boulder");
    case TechnicalMesh::conifer:return encode_technical_nif(conifer(),"Technical Conifer");
    case TechnicalMesh::shrub:return encode_technical_nif(shrub(),"Technical Shrub");
    }
    fail("unknown technical mesh kind");
}

std::array<sky::SceneFrame,10> make_technical_avatar_parts() {
    std::array<sky::SceneFrame,10> out;
    auto decode=[](TechnicalGeometry g,std::string_view name){
        auto bytes=encode_technical_nif(std::move(g),name);
        auto doc=parse_nif(bytes);
        if(doc.meshes.size()!=1||!doc.diagnostics.empty())fail("technical avatar NIF import failed");
        sky::SceneFrame frame;
        append_nif_mesh(doc.meshes.front(),frame,technical_mesh_units_per_meter);
        return frame;
    };
    out[0]=decode(avatar_torso(),"Technical Torso");out[1]=decode(avatar_head(),"Technical Head");
    out[2]=decode(avatar_upper_arm(),"Technical Upper Arm L");out[3]=decode(avatar_lower_arm(),"Technical Lower Arm L");
    out[4]=decode(avatar_upper_arm(),"Technical Upper Arm R");out[5]=decode(avatar_lower_arm(),"Technical Lower Arm R");
    out[6]=decode(avatar_thigh(),"Technical Thigh L");out[7]=decode(avatar_shin(),"Technical Shin L");
    out[8]=decode(avatar_thigh(),"Technical Thigh R");out[9]=decode(avatar_shin(),"Technical Shin R");
    return out;
}

} // namespace sky::assets
