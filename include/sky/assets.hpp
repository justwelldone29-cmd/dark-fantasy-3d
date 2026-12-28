#pragma once

// Clean-room read-only Skyrim asset interoperability. No game files are bundled.
#include "sky/types.hpp"
#include <array>
#include <cstddef>
#include <cstdint>
#include <optional>
#include <span>
#include <string>
#include <string_view>
#include <vector>

namespace sky::assets {

using Bytes = std::span<const std::uint8_t>;

struct Limits {
    std::size_t max_file_bytes = 256u * 1024u * 1024u;
    std::size_t max_blocks = 100000;
    std::size_t max_strings = 100000;
    std::size_t max_string_bytes = 1024u * 1024u;
    std::size_t max_total_string_bytes = 32u * 1024u * 1024u;
    std::size_t max_meshes = 10000;
    std::size_t max_graph_edges = 1000000;
    std::size_t max_texture_slots = 100000;
    std::size_t max_vertices = 2000000;  // total decoded NIF vertex budget
    std::size_t max_indices = 6000000;   // total decoded NIF triangle-index budget
    std::size_t max_graph_depth = 256;
    std::size_t max_subresources = 8192;
    std::uint32_t max_texture_dimension = 16384;
    std::size_t max_decoded_bytes = 128u * 1024u * 1024u;
};

// NIF supports TES IV 20.0.0.5, User Version 10/11, Bethesda 11, and
// retained TES V regression formats 20.2.0.7/83/100. Offsets relative to input.
struct NifBlock {
    std::uint16_t type_index{};
    std::size_t offset{}, size{};
};
struct NifHeader {
    std::uint32_t version{}, user_version{}, bs_version{};
    std::uint8_t endian{};
    bool has_serialized_block_sizes = true; // false for Oblivion
    std::string author, process_script, export_script;
    std::vector<std::string> block_types;
    std::vector<std::string> strings;
    std::vector<NifBlock> blocks;
    std::vector<std::int32_t> roots;
    std::size_t payload_offset{}, footer_offset{};
};

struct NifTransform {
    sky::Vec3 translation{};
    // 3x3 rotation serialized column-major, as in NIF.
    std::array<float, 9> rotation{1,0,0, 0,1,0, 0,0,1};
    float scale = 1.0f;
};

struct NifVertex {
    sky::Vec3 position{}, normal{};
    std::array<float, 2> uv{};
    std::array<float, 4> color{1,1,1,1};
};

struct NifMesh {
    std::size_t source_block{};
    std::optional<std::size_t> data_block;
    std::string name;
    NifTransform local_transform{}, world_transform{};
    bool world_transform_valid = false;
    bool has_normals = false, has_uv = false, has_colors = false;
    bool has_skin = false;
    std::int32_t shader_property = -1;
    std::optional<std::uint32_t> lighting_shader_type;
    std::optional<std::uint32_t> legacy_base_uv_set;
    bool legacy_base_transform = false;
    std::array<float,2> shader_uv_offset{0,0}, shader_uv_scale{1,1};
    // Raw spellings from the NIF. Do NOT pass directly to filesystem APIs.
    std::vector<std::string> texture_paths;
    std::vector<NifVertex> vertices;
    std::vector<std::uint32_t> indices;
};

struct NifDiagnostic {
    std::size_t block_index{};
    std::string reason;
};
struct NifDocument {
    NifHeader header;
    std::vector<NifMesh> meshes;
    // Unsupported known shape/graph variants (not errors). A successful parse
    // of a block table is NOT proof all its content can be rendered.
    std::vector<NifDiagnostic> diagnostics;
};

// Strict header, block table and footer validation. TES IV has no serialized
// block sizes, so this also walks the known sequential block layouts to compute
// actual offsets/sizes. An unsupported TES IV block must fail closed; unlike
// TES V, its size cannot be safely skipped or guessed.
NifHeader parse_nif_header(Bytes bytes, const Limits& limits = {});
NifDocument parse_nif(Bytes bytes, const Limits& limits = {});

// Append a supported static unskinned, world-transform-resolved triangle mesh
// to SceneFrame with world-space normals, original UVs and vertex RGB.
// NIF native Z-up -> engine Y-up (x,z,-y). Scale is configurable; no
// assumed native units per metre. Each append produces one contiguous batch.
// texture_index is a caller-resolved, already present frame.textures index,
// or -1 for no texture. A bound texture requires source UVs and a safe
// documented diffuse-slot path. No filesystem access occurs in this function.
void append_nif_mesh(const NifMesh& mesh, sky::SceneFrame& frame,
                     float nif_units_per_meter = 1.0f,
                     std::int32_t texture_index = -1);

// Return a safe, lowercase ASCII-relative textures/... lookup key; empty for
// invalid/absolute/parent traversal (including rejected Windows drive paths).
std::optional<std::string> normalise_texture_path(std::string_view raw);

// BSLightingShaderProperty slot 0, or legacy NiTexturingProperty base texture
// if external, UV set 0 and no unapplied texture transform.
// No fallback to other slots, inferred filenames, or invented materials.
std::optional<std::string> normalised_diffuse_texture_path(const NifMesh& mesh);

enum class DdsFormat {
    rgb_masked,
    rgba8,
    bgra8,
    bgrx8,
    bc1,
    bc2,
    bc3,
    bc4_unorm,
    bc4_snorm,
    bc5_unorm,
    bc5_snorm,
    bc6h_ufloat,
    bc6h_sfloat,
    bc7
};

struct DdsSubresource {
    std::uint32_t layer{}, face{}, level{}, width{}, height{};
    std::size_t offset{}, size{}, row_pitch{};
};

struct DdsImage {
    std::uint32_t width{}, height{}, mip_count{}, array_size{1}, faces{1};
    DdsFormat format = DdsFormat::rgba8;
    bool srgb = false, dx10_header = false;
    std::uint32_t alpha_mode{}; // DDS_HEADER_DXT10 miscFlags2 & 7
    std::uint32_t dxgi_format{}; // 0 for legacy format
    std::uint32_t bits_per_pixel{}, red_mask{}, green_mask{}, blue_mask{}, alpha_mask{};
    std::size_t data_offset{}, data_end{};
    std::vector<DdsSubresource> subresources; // layer, face +X/-X/+Y/-Y/+Z/-Z, mip
};

// Bounded DDS 2D and complete six-face cube/cube-array metadata. Unknown,
// typeless, volume and unsupported layouts fail explicitly. No GPU upload yet.
DdsImage parse_dds(Bytes bytes, const Limits& limits = {});

// CPU decode of one supported subresource into tight RGBA8 bytes. Data is
// kept in its declared encoded color space (sRGB bytes are not linearized).
// Signed BC4/5, BC6H and BC7 are metadata-only, rejected for CPU decode.
std::vector<std::uint8_t> decode_dds_rgba8(Bytes bytes, const DdsImage& image,
                                           std::size_t subresource = 0,
                                           const Limits& limits = {});

// Minimal deterministic original fixtures for host or Android integration
// tests. These are newly constructed binary tests, not Bethesda assets.
// false produces classic LE NiTriShape/NiTriShapeData (stream 83).
std::vector<std::uint8_t> make_test_nif(bool special_edition = true);
// Original TES IV 20.0.0.5/11 fixture; false triangle-list, true triangle-strips.
std::vector<std::uint8_t> make_oblivion_test_nif(bool triangle_strips = false);
std::vector<std::uint8_t> make_test_dds();
// Original 256x256 RGBA8 diagnostic texture: red/green encode X/Y and blue
// alternates in 32-pixel checker squares. No proprietary content.
std::vector<std::uint8_t> make_technical_texture_dds();
// Serialize caller-owned, tightly packed RGBA8 pixels in a single-level DX10
// DDS. Does not resample or convert color space. Explicit SRGB declaration.
std::vector<std::uint8_t> make_rgba8_dds(std::uint32_t width, std::uint32_t height,
                                         Bytes rgba, bool srgb = true,
                                         const Limits& limits = {});

// Original static geometry diagnostics for M3. Every model is serialized to
// TES IV 20.0.0.5/11 NIF and decoded by the real asset path; native units 70/m.
// Ground-origin natural proxies exercise placed references, not Skyrim art.
enum class TechnicalMesh { boulder, conifer, shrub };
inline constexpr float technical_mesh_units_per_meter=70.0f;
std::vector<std::uint8_t> make_technical_mesh_nif(TechnicalMesh kind);

// Ten independent joint-local meshes for a non-game technical mannequin.
// Same order as runtime third-person pose; each immutable part is imported
// through the static NIF parser then converted to engine Y-up metres.
// These are rigid articulated proxy pieces, not skin/HKX animation assets.
std::array<sky::SceneFrame,10> make_technical_avatar_parts();

} // namespace sky::assets
