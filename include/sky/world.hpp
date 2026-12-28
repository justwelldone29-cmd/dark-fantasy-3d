#pragma once

#include "sky/data.hpp"
#include "sky/types.hpp"

#include <array>
#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <memory>
#include <optional>
#include <span>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

namespace sky::world {

// Full (non-ESL) FormIDs normalized to the explicit ordered plugin list.
using FormId = std::uint32_t;
inline constexpr std::size_t land_side = 33;
inline constexpr std::size_t land_vertices = land_side * land_side;
inline constexpr float cell_game_units = 4096.0f;
inline constexpr float default_game_units_per_meter = 70.0f;
// Diagnostic single-layer texture repeat, not the original LAND material mapping.
inline constexpr float terrain_probe_texture_repeat_game_units = 140.0f;

struct Limits {
    std::size_t max_records = 2'000'000; // Total across the load order.
    std::size_t max_cells = 200'000;
    std::size_t max_children_per_cell = 100'000;
    std::size_t max_cached_cells = 16;
    std::size_t max_cached_references = 100'000;
    std::size_t max_stream_cells = 81;
    std::size_t max_stream_references = 100'000;
    std::size_t max_mesh_vertices = 1'000'000;
    std::size_t max_path_bytes = 1024;
    std::size_t max_land_layers = 64;
    std::size_t max_land_alpha_samples = 64 * 289;
    std::size_t max_land_texture_ids = 4096;
    std::uint32_t max_radius = 16;
    float game_units_per_meter = default_game_units_per_meter;
    // Explicit partial exterior preview only. Strict mode is the default.
    bool allow_partial_preview = false;
    std::size_t max_form_id_diagnostics = 32;
};

struct CellGrid {
    std::int32_t x = 0, y = 0;
    bool operator==(const CellGrid&) const noexcept = default;
};

struct CellKey {
    FormId worldspace = 0;
    CellGrid grid{};
    bool operator==(const CellKey&) const noexcept = default;
};

struct CellKeyHash {
    std::size_t operator()(const CellKey&) const noexcept;
};

enum class CellKind { exterior, interior, ungridded_exterior };

struct Worldspace {
    FormId id = 0;
    std::string editor_id;
    FormId parent = 0; // WNAM, if present and nonzero.
    std::optional<float> default_land_height_game_units;
    std::optional<float> default_water_height_game_units;
    // Classic Oblivion WRLD metadata, not yet rendered or simulated.
    FormId climate = 0, water_type = 0;
    std::optional<std::uint8_t> world_flags;
};

struct Cell {
    FormId id = 0;
    FormId worldspace = 0; // 0 for interior.
    CellKind kind = CellKind::interior;
    std::optional<CellGrid> grid;
    std::uint16_t cell_flags = 0;
    std::uint32_t grid_flags = 0; // Optional third XCLC uint32.
    std::string editor_id;
    std::optional<float> water_height_game_units;
    // Classic CELL overrides; absent/zero does not infer a default.
    FormId climate = 0, water_type = 0;
};

struct LandAlphaSample {
    std::uint16_t vertex=0, unknown=0; // 17×17 local quadrant index.
    float opacity=0;
};
struct LandTextureLayer {
    FormId texture=0; // normalized LTEX FormID, 0 if absent.
    std::uint8_t quadrant=0, unknown=0;
    std::int16_t layer_index=0;
    std::optional<std::string> diffuse_path; // actual classic LTEX ICON path, if resolvable.
    std::vector<LandAlphaSample> alpha;
};

struct Terrain {
    FormId id = 0;
    // Absolute heights decoded from TES4/TES5 VHGT, native units, row-major [y][x].
    std::array<float, land_vertices> heights_game_units{};
    // Only present when a valid VCLR exists. No invented material/color data.
    std::optional<std::array<std::uint8_t, land_vertices * 3>> colors_rgb;
    std::optional<std::array<std::int8_t, land_vertices * 3>> normals_xyz;
    // Classic LAND metadata. Alpha layers are retained, but not blended by
    // append_terrain_mesh; callers may resolve/render actual base texture paths.
    std::array<std::optional<LandTextureLayer>,4> base_textures;
    std::vector<LandTextureLayer> overlay_textures;
    std::vector<FormId> texture_ids; // optional classic VTEX FormIDs.
};

struct Reference {
    FormId id = 0, base = 0, cell = 0;
    std::uint32_t type = 0, flags = 0, base_type = 0;
    std::int32_t child_group_type = 0;
    // Skyrim raw position X,Y,Z (Z up) and Euler angles in radians.
    Vec3 position_game_units{}, rotation_radians{};
    float scale = 1.0f;
    bool unresolved_base = false;
    std::optional<std::string> model_path; // normalized "meshes/...nif" only.
    [[nodiscard]] bool initially_disabled() const noexcept { return (flags & 0x800u) != 0; }
    [[nodiscard]] bool persistent() const noexcept { return (flags & 0x400u) != 0 || child_group_type == 8; }
};

struct CellData {
    Cell cell;
    std::optional<Terrain> terrain;
    std::vector<Reference> references;
    // Mesh paths are only actual MODL values; unresolved references have no fabricated geometry.
};

struct Stats {
    std::size_t worlds = 0, cells = 0, exterior_cells = 0, interior_cells = 0;
    std::size_t ungridded_cells = 0, land_records = 0, reference_records = 0;
    std::size_t unmapped_children = 0, duplicate_land = 0, overrides = 0;
    std::size_t deleted_winners = 0, duplicate_grid = 0;
    std::size_t skipped_unmapped_records = 0, skipped_ambiguous_records = 0;
    std::size_t skipped_bad_world_records = 0, unmapped_optional_fields = 0;
    std::size_t skipped_malformed_references = 0, skipped_texture_fields = 0;
};

struct CacheStats { std::size_t hits = 0, misses = 0, evictions = 0, cells = 0, references = 0; };

struct StreamWindow {
    std::vector<std::shared_ptr<const CellData>> cells; // nearest-first deterministic order
    std::size_t total_references = 0;
    bool cell_budget_exhausted = false, reference_budget_exhausted = false;
};

// Validate and decode *only* original 1096-byte TES4/TES5 VHGT payloads.
// Reject malformed size/nonfinite heights. No game data is shipped.
std::array<float, land_vertices> decode_vhgt(std::span<const std::uint8_t> bytes);

// Piecewise triangle height on a decoded LAND, coordinates local to its Skyrim cell.
// A query outside [0,4096] returns no sample. Uses current technical mesh winding.
std::optional<float> sample_terrain_height(const Terrain&, float local_x_game_units,
                                           float local_y_game_units);

// Coordinate bridges: engine +Y is up, engine +X = Skyrim +X, engine +Z = Skyrim -Y.
Vec3 to_engine_position(Vec3 game_position, float game_units_per_meter = default_game_units_per_meter);
float cell_size_meters(float game_units_per_meter = default_game_units_per_meter);
CellGrid grid_at(Vec3 engine_position, float game_units_per_meter = default_game_units_per_meter);

// Append only the decoded LAND vertices/triangles; normalize decoded VNML or
// derive normals from heights when absent/zero. World-space planar UVs use the
// diagnostic repeat above. White fallback means no VCLR, not a texture.
void append_terrain_mesh(const Terrain&, CellGrid, SceneFrame&,
                         float game_units_per_meter = default_game_units_per_meter,
                         std::size_t max_vertices = 1'000'000);

// Apply the placed-reference transform to vertices already converted by the asset bridge.
// Rotation is the provisional TES XYZ local-angle convention; real-data parity still requires validation.
void transform_imported_vertices(std::span<Vertex>, const Reference&,
                                 float game_units_per_meter = default_game_units_per_meter);

class Index {
public:
    // Owns plugins, resolving full-plugin local FormIDs via ordered TES4 MAST lists.
    // Order must be dependencies-first. Light/ESL/FE IDs are rejected, not guessed.
    static Index build(std::vector<data::Plugin> load_order, const Limits& = {});
    static Index build(data::Plugin plugin, const Limits& = {});
    Index(Index&&) noexcept = default;
    Index& operator=(Index&&) noexcept = default;
    Index(const Index&) = delete;
    Index& operator=(const Index&) = delete;

    [[nodiscard]] const Stats& stats() const noexcept { return stats_; }
    [[nodiscard]] const std::vector<std::string>& form_id_diagnostics() const noexcept { return form_id_diagnostics_; }
    [[nodiscard]] const Limits& limits() const noexcept { return limits_; }
    [[nodiscard]] const std::unordered_map<FormId, Worldspace>& worldspaces() const noexcept { return worlds_; }
    [[nodiscard]] const std::unordered_map<FormId, Cell>& cells() const noexcept { return cells_; }
    [[nodiscard]] const Cell* find_cell(FormId) const noexcept;
    [[nodiscard]] const Cell* find_exterior(FormId worldspace, CellGrid) const noexcept;
    [[nodiscard]] std::vector<FormId> ungridded_cells(FormId worldspace) const;
    [[nodiscard]] std::optional<FormId> normalize_form_id(std::size_t plugin_index, std::uint32_t raw_id) const;

    // Lazy payload reads; callers may retain the returned immutable snapshot across eviction.
    [[nodiscard]] std::shared_ptr<const CellData> load_cell(FormId);
    [[nodiscard]] StreamWindow stream_window(FormId worldspace, CellGrid center, std::uint32_t radius);
    [[nodiscard]] std::optional<float> sample_height(FormId worldspace, Vec3 engine_position);
    [[nodiscard]] CacheStats cache_stats() const noexcept;
    void clear_cache() noexcept;

private:
    Index() = default;
    struct RecordLoc { std::size_t plugin = 0, record = 0; };
    struct Binding { data::Plugin plugin; std::vector<std::uint8_t> local_slots; };
    struct Children { std::optional<RecordLoc> land; std::vector<RecordLoc> refs; };
    struct Cached { std::shared_ptr<const CellData> snapshot; std::uint64_t stamp = 0; };

    Limits limits_{};
    Stats stats_{};
    std::vector<Binding> bindings_;
    std::unordered_map<FormId, RecordLoc> winners_;
    std::unordered_map<FormId, Worldspace> worlds_;
    std::unordered_map<FormId, Cell> cells_;
    std::unordered_map<CellKey, FormId, CellKeyHash> exterior_;
    std::unordered_map<FormId, Children> children_;
    std::unordered_map<FormId, Cached> cache_;
    std::uint64_t clock_ = 0;
    CacheStats cache_stats_{};
    std::size_t cached_references_ = 0;
    std::vector<std::string> form_id_diagnostics_;

    [[nodiscard]] FormId required_form_id(std::size_t plugin, std::uint32_t raw_id, std::string_view context={}) const;
    [[nodiscard]] FormId optional_form_id(const RecordLoc&,const data::RecordPayload&,const data::Subrecord&);
    [[nodiscard]] std::string record_context(const RecordLoc&) const;
    [[nodiscard]] std::string form_id_error(std::size_t plugin,std::uint32_t raw_id,std::string_view context) const;
    void note_diagnostic(std::string);
    [[nodiscard]] FormId ancestor_form_id(const RecordLoc&, std::int32_t group_type) const;
    [[nodiscard]] Reference read_reference(const RecordLoc&, FormId cell,
        std::unordered_map<FormId, std::optional<std::string>>& model_paths) const;
    [[nodiscard]] std::optional<Terrain> read_terrain(const RecordLoc&);
    [[nodiscard]] std::optional<std::string> resolve_model_path(FormId base) const;
    [[nodiscard]] std::optional<std::string> resolve_oblivion_land_texture_path(FormId base) const;
};

// Creates a tiny original technical ESP fixture in the explicit writable directory.
// Includes WRLD/CELL/LAND/REFR/STAT only; no scene, story, NPC, art, or original game content.
std::filesystem::path write_probe_fixture(const std::filesystem::path& writable_directory);

// M2: connected technical terrain fixture, not a gameplay map. WRLD 0x200,
// nine CELL/LAND records on a [-1,1] x [-1,1] grid; no placed objects.
inline constexpr FormId terrain_probe_world = 0x200;
inline constexpr std::int32_t terrain_probe_min_cell = -1, terrain_probe_max_cell = 1;
std::filesystem::path write_terrain_probe_fixture(const std::filesystem::path& writable_directory);

// M3: separate compact import fixture in an ESM. The route and reference
// positions are deterministic numerical integration data, not Skyrim geography.
// Nine [-1,1] cells with IDs 0x301 + 2*((y+1)*3+(x+1)), LAND ID = CELL+1.
inline constexpr FormId location_probe_world = 0x300;
inline constexpr FormId location_probe_boulder = 0x320, location_probe_conifer = 0x321,
                        location_probe_shrub = 0x322;
// Position is horizontally on the test route; query the imported LAND for Y.
inline constexpr Vec3 location_probe_spawn_game_units{1408,-2048,0};
inline constexpr float location_probe_spawn_yaw = 0.5f;
std::filesystem::path write_location_probe_fixture(const std::filesystem::path& writable_directory);

// M4 classic Oblivion 2006 fixture: genuine 20-byte TES4 records/GRUP and
// HEDR1.0, single-byte CELL DATA, 8-byte XCLC; same numeric M3 probe geometry.
inline constexpr FormId oblivion_probe_world=0x600;
inline constexpr FormId oblivion_probe_boulder=0x620,oblivion_probe_conifer=0x621,
                        oblivion_probe_shrub=0x622,oblivion_probe_land_texture=0x623;
inline constexpr Vec3 oblivion_probe_spawn_game_units=location_probe_spawn_game_units;
inline constexpr float oblivion_probe_spawn_yaw=location_probe_spawn_yaw;
std::filesystem::path write_oblivion_probe_fixture(const std::filesystem::path& writable_directory);

} // namespace sky::world
