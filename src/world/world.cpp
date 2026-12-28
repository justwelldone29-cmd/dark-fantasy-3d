#include "sky/world.hpp"

#include <algorithm>
#include <cmath>
#include <limits>
#include <iomanip>
#include <sstream>
#include <stdexcept>
#include <tuple>
#include <unordered_set>
#include <utility>

namespace sky::world {
namespace {
using data::fourcc;
using data::read_f32;
using data::read_i32;
using data::read_u16;
using data::read_u32;
using BytesView = std::span<const std::uint8_t>;

class WorldFormatError : public std::runtime_error { using std::runtime_error::runtime_error; };
[[noreturn]] void malformed(std::string message) {
    throw WorldFormatError("world import: " + std::move(message));
}

std::string hex_number(std::uint64_t n,unsigned width=8) {
    std::ostringstream s;s<<"0x"<<std::hex<<std::uppercase<<std::setw(static_cast<int>(width))<<std::setfill('0')<<n;return s.str();
}
bool recoverable_data_error(const data::DataError& error) {
    // A malformed individual payload can be absent in an explicit preview;
    // changed files, IO failures and exhausted parser resource limits are fatal.
    return error.code()==data::ErrorCode::malformed||error.code()==data::ErrorCode::truncated
        ||error.code()==data::ErrorCode::unsupported||error.code()==data::ErrorCode::missing;
}

void validate_units(float units) {
    if (!std::isfinite(units) || units < 0.0001f || units > 1'000'000.0f)
        malformed("invalid game units per metre");
}

float checked_float(double v) {
    if (!std::isfinite(v) || std::abs(v) > std::numeric_limits<float>::max())
        malformed("non-finite or out-of-range coordinate");
    return static_cast<float>(v);
}

float finite_field(BytesView bytes, std::size_t offset = 0) {
    return checked_float(read_f32(bytes, offset));
}

std::string copy_zstring(BytesView bytes, std::size_t max_bytes) {
    if (bytes.size() > max_bytes) malformed("string exceeds configured byte cap");
    const auto end = std::find(bytes.begin(), bytes.end(), std::uint8_t{0});
    if (end != bytes.end() && std::any_of(end, bytes.end(), [](auto c) { return c != 0; }))
        malformed("data follows string terminator");
    if (std::any_of(bytes.begin(), end, [](auto c) { return c < 0x20 || c == 0x7f; }))
        malformed("control byte in string");
    return {bytes.begin(), end};
}

std::string canonical_plugin_name(std::string value) {
    if (value.empty() || value == "." || value == ".." || value.size() > 1024)
        malformed("invalid plugin name");
    for (char& ch : value) {
        const auto c = static_cast<unsigned char>(ch);
        if (c < 0x20 || c == 0x7f || ch == '/' || ch == '\\' || ch == ':')
            malformed("master/plugin name must be a basename");
        if (ch >= 'A' && ch <= 'Z') ch = static_cast<char>(ch - 'A' + 'a');
    }
    return value;
}

BytesView field_view(const data::RecordPayload& p, std::uint32_t tag) {
    const auto* f = p.find(tag);
    return f ? p.view(*f) : BytesView{};
}

// Convert an unsigned on-disk signed byte without implementation-defined casts.
constexpr int signed_byte(std::uint8_t b) noexcept {
    return b < 128 ? static_cast<int>(b) : static_cast<int>(b) - 256;
}

Vec3 normal_unit(double x, double y, double z) {
    const double length = std::hypot(x,y,z);
    if (!std::isfinite(length) || length <= 0.0) malformed("invalid terrain normal");
    return {checked_float(x/length),checked_float(y/length),checked_float(z/length)};
}

Vec3 terrain_normal(const Terrain& terrain, std::size_t row, std::size_t col) {
    const std::size_t i = row*land_side+col;
    if (terrain.normals_xyz) {
        const auto& n = *terrain.normals_xyz;
        // VNML is signed XYZ in native TES axes. Zero has no direction.
        if (n[3*i] || n[3*i+1] || n[3*i+2])
            return normal_unit(n[3*i],n[3*i+2],-static_cast<double>(n[3*i+1]));
    }
    const auto left = col ? col-1 : col, right = std::min(col+1,land_side-1);
    const auto below = row ? row-1 : row, above = std::min(row+1,land_side-1);
    constexpr double stride = static_cast<double>(cell_game_units)/(land_side-1);
    const auto& h = terrain.heights_game_units;
    const double dx = (static_cast<double>(h[row*land_side+right])-h[row*land_side+left]) / ((right-left)*stride);
    const double dy = (static_cast<double>(h[above*land_side+col])-h[below*land_side+col]) / ((above-below)*stride);
    // TES normal (-dx,-dy,1) becomes (-dx,1,dy) in engine axes.
    return normal_unit(-dx,1.0,dy);
}

std::uint64_t mix64(std::uint64_t value) noexcept {
    // SplitMix64 finalizer, used only for hash distribution (not cryptography).
    value ^= value >> 30; value *= 0xbf58476d1ce4e5b9ull;
    value ^= value >> 27; value *= 0x94d049bb133111ebull;
    return value ^ (value >> 31);
}
} // namespace

std::size_t CellKeyHash::operator()(const CellKey& k) const noexcept {
    const std::uint64_t xy = (static_cast<std::uint64_t>(static_cast<std::uint32_t>(k.grid.x)) << 32)
                           | static_cast<std::uint32_t>(k.grid.y);
    return static_cast<std::size_t>(mix64(xy) ^ mix64(k.worldspace));
}

std::array<float, land_vertices> decode_vhgt(BytesView bytes) {
    // Classic TES4 and TES5 LAND/VHGT share f32 base, 33*33 signed deltas,
    // then 3 extra bytes. The sample geometry does not require conversion.
    if (bytes.size() != 4 + land_vertices + 3) malformed("VHGT is not the 1096-byte TES4/TES5 layout");
    const double base = finite_field(bytes);
    std::array<float, land_vertices> result{};
    // Each row starts relative to column 0 of the preceding row; later columns
    // are relative to the preceding column. Each on-disk step is 8 game units.
    double first_column = base;
    for (std::size_t row = 0; row < land_side; ++row) {
        const std::size_t at = row * land_side;
        first_column += signed_byte(bytes[4 + at]);
        double height = first_column;
        result[at] = checked_float(8.0 * height);
        for (std::size_t col = 1; col < land_side; ++col) {
            height += signed_byte(bytes[4 + at + col]);
            result[at + col] = checked_float(8.0 * height);
        }
    }
    return result;
}

std::optional<float> sample_terrain_height(const Terrain& terrain, float local_x, float local_y) {
    if (!std::isfinite(local_x) || !std::isfinite(local_y)
        || local_x < 0 || local_y < 0 || local_x > cell_game_units || local_y > cell_game_units)
        return std::nullopt;
    constexpr double stride = static_cast<double>(cell_game_units) / (land_side - 1);
    const double x = local_x / stride, y = local_y / stride;
    const auto ix = std::min(static_cast<std::size_t>(x),land_side-2);
    const auto iy = std::min(static_cast<std::size_t>(y),land_side-2);
    const double u=x-ix, v=y-iy;
    const auto a=iy*land_side+ix, b=a+1, c=a+land_side, d=c+1;
    const auto& h=terrain.heights_game_units;
    // The same diagonal (b,c) used by append_terrain_mesh, not bilinear interpolation.
    double value;
    if (u+v <= 1.0) value=(1.0-u-v)*h[a] + u*h[b] + v*h[c];
    else value=(u+v-1.0)*h[d] + (1.0-v)*h[b] + (1.0-u)*h[c];
    return checked_float(value);
}

Vec3 to_engine_position(Vec3 v, float units) {
    validate_units(units);
    return {checked_float(static_cast<double>(v.x) / units),
            checked_float(static_cast<double>(v.z) / units),
            checked_float(-static_cast<double>(v.y) / units)};
}

float cell_size_meters(float units) {
    validate_units(units);
    return cell_game_units / units;
}

CellGrid grid_at(Vec3 v, float units) {
    validate_units(units);
    // Converting back through game units avoids accumulating cell-size rounding.
    auto cell_number = [units](double coord) {
        double relative = coord * units / static_cast<double>(cell_game_units);
        if (!std::isfinite(relative)) malformed("position outside addressable cell grid");
        // A vertex emitted at a true cell edge may round slightly below it in
        // float metres. Treat that *exact rounded edge* as the next cell, but
        // do not move nearby representable positions across the boundary.
        const double nearest = std::round(relative);
        const double edge = nearest * cell_game_units / units;
        if (std::abs(edge) <= std::numeric_limits<float>::max()
            && coord == static_cast<double>(static_cast<float>(edge))) relative = nearest;
        const double n = std::floor(relative);
        if (!std::isfinite(n) || n < std::numeric_limits<std::int32_t>::min()
                              || n > std::numeric_limits<std::int32_t>::max())
            malformed("position outside addressable cell grid");
        return static_cast<std::int32_t>(n);
    };
    (void)checked_float(v.y);
    return {cell_number(v.x), cell_number(-static_cast<double>(v.z))};
}

void append_terrain_mesh(const Terrain& terrain, CellGrid grid, SceneFrame& frame,
                         float units, std::size_t max_vertices) {
    validate_units(units);
    const auto first = frame.vertices.size();
    if (first > max_vertices || land_vertices > max_vertices - first
        || first > std::numeric_limits<std::uint32_t>::max() - land_vertices)
        malformed("terrain vertex budget exhausted");
    constexpr std::size_t nindices = (land_side - 1) * (land_side - 1) * 6;
    if (nindices > frame.indices.max_size() - frame.indices.size())
        malformed("terrain index budget exhausted");
    // Validate before mutating frame. Existing vertices may be from NIFs or other cells.
    for (float height : terrain.heights_game_units) (void)checked_float(height / static_cast<double>(units));
    frame.vertices.reserve(first + land_vertices);
    frame.indices.reserve(frame.indices.size() + nindices);
    constexpr double stride = static_cast<double>(cell_game_units) / (land_side - 1);
    const double x0 = static_cast<double>(grid.x) * cell_game_units;
    const double y0 = static_cast<double>(grid.y) * cell_game_units;
    for (std::size_t row = 0; row < land_side; ++row) {
        for (std::size_t col = 0; col < land_side; ++col) {
            const std::size_t i = row * land_side + col;
            const Vec3 position{checked_float((x0 + col * stride) / units),
                checked_float(terrain.heights_game_units[i] / static_cast<double>(units)),
                checked_float(-(y0 + row * stride) / units)};
            Vec3 color{1.0f, 1.0f, 1.0f};
            if (terrain.colors_rgb) {
                const auto& c = *terrain.colors_rgb;
                color = {c[3*i] / 255.0f, c[3*i+1] / 255.0f, c[3*i+2] / 255.0f};
            }
            const Vec3 normal = terrain_normal(terrain,row,col);
            // Diagnostic repeat in global TES XY coordinates. Both neighbouring
            // cells emit exactly the same boundary UVs, even at negative grids.
            const std::array<float,2> uv{
                checked_float((x0+col*stride)/terrain_probe_texture_repeat_game_units),
                checked_float((y0+row*stride)/terrain_probe_texture_repeat_game_units)};
            frame.vertices.push_back({position, color, normal, uv});
        }
    }
    const auto start = static_cast<std::uint32_t>(first);
    for (std::size_t row = 0; row + 1 < land_side; ++row) {
        for (std::size_t col = 0; col + 1 < land_side; ++col) {
            const auto a = start + static_cast<std::uint32_t>(row * land_side + col);
            const auto b = a + 1;
            const auto c = a + static_cast<std::uint32_t>(land_side);
            const auto d = c + 1;
            // Canonical engine winding faces +Y, because Skyrim +Y -> engine -Z.
            frame.indices.insert(frame.indices.end(), {a,b,c, b,d,c});
        }
    }
}

void transform_imported_vertices(std::span<Vertex> vertices, const Reference& ref, float units) {
    validate_units(units);
    if (!std::isfinite(ref.scale) || ref.scale <= 0.0f)
        malformed("invalid placed-reference scale");
    const auto tr = to_engine_position(ref.position_game_units, units);
    const double rx = checked_float(ref.rotation_radians.x);
    const double ry = checked_float(ref.rotation_radians.y);
    const double rz = checked_float(ref.rotation_radians.z);
    const double cx = std::cos(rx), sx = std::sin(rx);
    const double cy = std::cos(ry), sy = std::sin(ry);
    const double cz = std::cos(rz), sz = std::sin(rz);
    // Undo axis conversion (not scale), apply an explicitly provisional TES
    // rotation Rz*Ry*Rx, convert back, then translate. Vertex inputs are metres.
    auto rotate = [&](Vec3 v,double scale) {
        const double x = static_cast<double>(v.x) * scale;
        const double y = -static_cast<double>(v.z) * scale;
        const double z = static_cast<double>(v.y) * scale;
        const double y1 = cx*y - sx*z, z1 = sx*y + cx*z;
        const double x2 = cy*x + sy*z1, z2 = -sy*x + cy*z1;
        const double x3 = cz*x2 - sz*y1, y3 = sz*x2 + cz*y1;
        return std::array<double,3>{x3,z2,-y3};
    };
    auto placed = [&](const Vertex& v) {
        const auto p=rotate(v.position,ref.scale);
        return Vec3{checked_float(tr.x+p[0]),checked_float(tr.y+p[1]),checked_float(tr.z+p[2])};
    };
    auto rotated_normal = [&](const Vertex& v) {
        // Uniform placement scale does not affect a unit normal. Apply rotation only.
        const auto n=rotate(v.normal,1.0);
        return Vec3{checked_float(n[0]),checked_float(n[1]),checked_float(n[2])};
    };
    // Transactional with respect to malformed input.
    for (const auto& v : vertices) { (void)placed(v); (void)rotated_normal(v); }
    for (auto& v : vertices) { v.normal=rotated_normal(v); v.position=placed(v); }
}

std::optional<FormId> Index::normalize_form_id(std::size_t p, std::uint32_t raw_id) const {
    if (p >= bindings_.size()) return std::nullopt;
    if (raw_id == 0) return FormId{0};
    const auto local = static_cast<std::size_t>(raw_id >> 24);
    const auto& slots = bindings_[p].local_slots;
    if (local >= slots.size()) return std::nullopt;
    return (static_cast<FormId>(slots[local]) << 24) | (raw_id & 0x00ffffffu);
}

std::string Index::record_context(const RecordLoc& loc) const {
    const auto& plugin=bindings_.at(loc.plugin).plugin;
    const auto& rec=plugin.records().at(loc.record);
    return plugin.path().filename().string()+" "+data::tag_string(rec.type)+" raw="+hex_number(rec.form_id)+" offset="+hex_number(rec.offset);
}

std::string Index::form_id_error(std::size_t p,std::uint32_t raw_id,std::string_view context) const {
    const auto& binding=bindings_.at(p);
    std::string text="FormID "+hex_number(raw_id)+" local master index "+std::to_string(raw_id>>24)
        +" is outside MAST+self slots ("+std::to_string(binding.local_slots.size())+") in "+binding.plugin.path().filename().string();
    if(!context.empty())text+="; "+std::string(context);
    return text;
}

void Index::note_diagnostic(std::string message) {
    if(form_id_diagnostics_.size()<limits_.max_form_id_diagnostics)form_id_diagnostics_.push_back(std::move(message));
}

FormId Index::required_form_id(std::size_t p, std::uint32_t raw_id,std::string_view context) const {
    const auto id = normalize_form_id(p, raw_id);
    if (!id) malformed(form_id_error(p,raw_id,context));
    return *id;
}

FormId Index::optional_form_id(const RecordLoc& loc,const data::RecordPayload& payload,const data::Subrecord& f) {
    if(f.size!=4) {
        const auto context=record_context(loc)+" field="+data::tag_string(f.type);
        if(!limits_.allow_partial_preview)malformed(context+" invalid optional FormID size");
        ++stats_.unmapped_optional_fields;note_diagnostic("omitted optional field: "+context+" invalid size "+std::to_string(f.size));return 0;
    }
    const auto raw=read_u32(payload.view(f));
    if(auto id=normalize_form_id(loc.plugin,raw))return *id;
    const auto context=record_context(loc)+" field="+data::tag_string(f.type);
    if(!limits_.allow_partial_preview)malformed(form_id_error(loc.plugin,raw,context));
    ++stats_.unmapped_optional_fields;note_diagnostic("omitted optional field: "+form_id_error(loc.plugin,raw,context));return 0;
}

FormId Index::ancestor_form_id(const RecordLoc& loc, std::int32_t group_type) const {
    const auto& plugin = bindings_.at(loc.plugin).plugin;
    const auto& groups = plugin.groups();
    auto i = plugin.records().at(loc.record).parent_group;
    std::size_t visited = 0;
    while (i != data::no_group) {
        if (i >= groups.size() || ++visited > groups.size())
            malformed("broken parent group chain");
        const auto& group = groups[i];
        if (group.type == group_type) {
            if(auto id=normalize_form_id(loc.plugin,group.label))return *id;
            malformed(form_id_error(loc.plugin,group.label,record_context(loc)+" parent GRUP type="+std::to_string(group_type)+" offset="+hex_number(group.offset)));
        }
        i = group.parent_group;
    }
    return 0;
}

Index Index::build(data::Plugin plugin, const Limits& limits) {
    std::vector<data::Plugin> plugins;
    plugins.push_back(std::move(plugin));
    return build(std::move(plugins), limits);
}

Index Index::build(std::vector<data::Plugin> plugins, const Limits& limits) {
    validate_units(limits.game_units_per_meter);
    if (plugins.empty() || plugins.size() > 254)
        malformed("load order must contain 1..254 full plugins");
    if (!limits.max_records || !limits.max_cells || !limits.max_children_per_cell
        || !limits.max_stream_cells || !limits.max_stream_references || !limits.max_path_bytes
        || !limits.max_land_layers || !limits.max_land_alpha_samples || !limits.max_land_texture_ids
        || limits.max_radius > 256)
        malformed("invalid world import limits");
    Index index;
    index.limits_ = limits;
    index.bindings_.reserve(plugins.size());
    std::unordered_map<std::string, std::uint8_t> slots;
    std::size_t record_total = 0;
    const auto format=plugins.front().header().format;
    for (std::size_t p = 0; p < plugins.size(); ++p) {
        auto& plugin = plugins[p];
        if(plugin.header().format!=format) malformed("mixed classic Oblivion and Skyrim-family plugin load order");
        const auto name = canonical_plugin_name(plugin.path().filename().string());
        if (plugin.header().light() || name.ends_with(".esl"))
            malformed("ESL/light plugins not supported by this milestone");
        if (!name.ends_with(".esm") && !name.ends_with(".esp"))
            malformed("expected an ESM or ESP basename");
        if (slots.contains(name)) malformed("duplicate plugin basename in load order");
        if (record_total > limits.max_records || plugin.records().size() > limits.max_records - record_total)
            malformed("record index budget exhausted");
        record_total += plugin.records().size();
        std::vector<std::uint8_t> local;
        for (const auto& master : plugin.header().masters) {
            const auto master_name = canonical_plugin_name(master);
            const auto it = slots.find(master_name);
            if (it == slots.end())
                malformed("master missing or appears after dependent plugin: " + master_name);
            if (std::find(local.begin(), local.end(), it->second) != local.end())
                malformed("duplicate MAST entry");
            local.push_back(it->second);
        }
        local.push_back(static_cast<std::uint8_t>(p));
        slots.emplace(name, static_cast<std::uint8_t>(p));
        index.bindings_.push_back({std::move(plugin), std::move(local)});
    }
    index.winners_.reserve(record_total);
    std::unordered_set<FormId> ambiguous;
    // Pass 1: build canonical FormID map, keep the last definition (including deleted tombstones).
    for (std::size_t p = 0; p < index.bindings_.size(); ++p) {
        const auto& records = index.bindings_[p].plugin.records();
        for (std::size_t r = 0; r < records.size(); ++r) {
            const auto& rec = records[r];
            if (rec.type == fourcc("TES4") || rec.form_id == 0) continue;
            const auto mapped=index.normalize_form_id(p,rec.form_id);
            if(!mapped) {
                const auto message=index.form_id_error(p,rec.form_id,index.record_context({p,r}));
                if(!limits.allow_partial_preview)malformed(message);
                ++index.stats_.skipped_unmapped_records;
                index.note_diagnostic("omitted unmapped record: "+message);
                continue;
            }
            const FormId id=*mapped;
            if(ambiguous.contains(id)) {
                ++index.stats_.skipped_ambiguous_records;
                index.note_diagnostic("omitted already ambiguous FormID "+hex_number(id)+": "+index.record_context({p,r}));
                continue;
            }
            const auto [it, fresh] = index.winners_.try_emplace(id, RecordLoc{p,r});
            if (!fresh) {
                const auto& previous = index.bindings_[it->second.plugin].plugin.records()[it->second.record];
                if(it->second.plugin==p||previous.type!=rec.type) {
                    const auto why=it->second.plugin==p?"same normalized FormID occurs twice in one plugin":"override changes the record signature";
                    const auto message=std::string(why)+" "+hex_number(id)+": "+index.record_context(it->second)+" and "+index.record_context({p,r});
                    if(!limits.allow_partial_preview)malformed(message);
                    index.stats_.skipped_ambiguous_records+=2;
                    index.note_diagnostic("omitted conflicting records: "+message);
                    ambiguous.insert(id);index.winners_.erase(it);continue;
                }
                it->second = RecordLoc{p,r};
                ++index.stats_.overrides;
            }
        }
    }
    // Visit only winners in dependency/record order. Parent groups are still local
    // to the source file; normalize labels using that file, not the winning cell.
    auto visit_active = [&](auto func) {
        for (std::size_t p = 0; p < index.bindings_.size(); ++p) {
            const auto& plugin = index.bindings_[p].plugin;
            const auto& records = plugin.records();
            for (std::size_t r = 0; r < records.size(); ++r) {
                const auto& rec = records[r];
                if (rec.type == fourcc("TES4") || rec.form_id == 0) continue;
                const auto id=index.normalize_form_id(p,rec.form_id);
                if(!id)continue; // counted once in pass 1.
                const auto winner=index.winners_.find(*id);
                if(winner==index.winners_.end()||winner->second.plugin!=p||winner->second.record!=r||rec.deleted())continue;
                try { func(*id,RecordLoc{p,r},rec); }
                catch(const WorldFormatError& e) {
                    if(!limits.allow_partial_preview)throw;
                    ++index.stats_.skipped_bad_world_records;
                    index.note_diagnostic("omitted malformed world record: "+index.record_context({p,r})+"; "+e.what());
                } catch(const data::DataError& e) {
                    if(!limits.allow_partial_preview||!recoverable_data_error(e))throw;
                    ++index.stats_.skipped_bad_world_records;
                    index.note_diagnostic("omitted malformed world payload: "+index.record_context({p,r})+"; "+e.what());
                }
            }
        }
    };
    for (const auto& [id, loc] : index.winners_) {
        (void)id;
        if (index.bindings_[loc.plugin].plugin.records()[loc.record].deleted())
            ++index.stats_.deleted_winners;
    }

    // Pass 2a: WRLD metadata, no LAND/reference payload reads yet.
    visit_active([&](FormId id, const RecordLoc& loc, const data::Record& rec) {
        if (rec.type != fourcc("WRLD")) return;
        const auto payload = index.bindings_[loc.plugin].plugin.read_record(loc.record);
        Worldspace world;
        world.id = id;
        world.editor_id = copy_zstring(field_view(payload, fourcc("EDID")), limits.max_path_bytes);
        if (const auto* f = payload.find(fourcc("WNAM"))) {
            world.parent=index.optional_form_id(loc,payload,*f);
        }
        const auto classic=index.bindings_[loc.plugin].plugin.header().format==data::PluginFormat::Oblivion;
        if(classic) {
            // In classic WRLD, CNAM/NAM2 are FormIDs and DATA is one byte.
            // Do not infer nonexistent TES5 DNAM defaults from those fields.
            if(const auto* f=payload.find(fourcc("CNAM"))) {
                world.climate=index.optional_form_id(loc,payload,*f);
            }
            if(const auto* f=payload.find(fourcc("NAM2"))) {
                world.water_type=index.optional_form_id(loc,payload,*f);
            }
            if(const auto* f=payload.find(fourcc("DATA"))) {
                if(f->size!=1)malformed("classic WRLD DATA size");
                world.world_flags=payload.view(*f)[0];
            }
        } else if (const auto* f = payload.find(fourcc("DNAM"))) {
            if (f->size != 8) malformed("WRLD DNAM size");
            const auto bytes = payload.view(*f);
            world.default_land_height_game_units = finite_field(bytes);
            world.default_water_height_game_units = finite_field(bytes, 4);
        }
        index.worlds_.emplace(id, std::move(world));
    });

    // Pass 2b: CELL metadata and exterior coordinate map.
    visit_active([&](FormId id, const RecordLoc& loc, const data::Record& rec) {
        if (rec.type != fourcc("CELL")) return;
        if (index.cells_.size() == limits.max_cells) throw std::runtime_error("world import: cell index budget exhausted");
        const auto payload = index.bindings_[loc.plugin].plugin.read_record(loc.record);
        Cell cell;
        cell.id = id;
        cell.worldspace = index.ancestor_form_id(loc, 1);
        cell.editor_id = copy_zstring(field_view(payload, fourcc("EDID")), limits.max_path_bytes);
        const auto classic=index.bindings_[loc.plugin].plugin.header().format==data::PluginFormat::Oblivion;
        bool has_flags = false;
        if (const auto* f = payload.find(fourcc("DATA"))) {
            const auto bytes = payload.view(*f);
            if (bytes.size() == 1) cell.cell_flags = bytes[0];
            else if (!classic&&bytes.size() == 2) cell.cell_flags = read_u16(bytes);
            else malformed("CELL DATA size");
            has_flags = true;
        }
        if (const auto* f = payload.find(fourcc("XCLC"))) {
            const auto bytes = payload.view(*f);
            if (bytes.size() != 8 && (classic||bytes.size()!=12)) malformed("CELL XCLC size");
            cell.grid = CellGrid{read_i32(bytes), read_i32(bytes,4)};
            if (bytes.size() == 12) cell.grid_flags = read_u32(bytes,8);
        }
        if (const auto* f = payload.find(fourcc("XCLW"))) {
            if (f->size != 4) malformed("CELL XCLW size");
            cell.water_height_game_units = finite_field(payload.view(*f));
        }
        if(classic) {
            if(const auto* f=payload.find(fourcc("XCCM"))) {
                cell.climate=index.optional_form_id(loc,payload,*f);
            }
            if(const auto* f=payload.find(fourcc("XCWT"))) {
                cell.water_type=index.optional_form_id(loc,payload,*f);
            }
        }

        const bool interior = has_flags ? (cell.cell_flags & 1u) != 0 : cell.worldspace == 0 && !cell.grid;
        if (interior) {
            if (cell.grid || cell.worldspace) malformed("interior CELL has exterior hierarchy or grid");
            cell.kind = CellKind::interior;
            ++index.stats_.interior_cells;
        } else {
            if (!cell.worldspace) malformed("exterior CELL lacks worldspace parent");
            if(limits.allow_partial_preview&&!index.worlds_.contains(cell.worldspace))malformed("exterior CELL parent WRLD unavailable in preview");
            if (cell.grid) {
                cell.kind = CellKind::exterior;
                const CellKey key{cell.worldspace,*cell.grid};
                const auto [it, fresh] = index.exterior_.try_emplace(key, id);
                if (!fresh) {
                    it->second = id;
                    ++index.stats_.duplicate_grid;
                }
                ++index.stats_.exterior_cells;
            } else {
                // A WRLD's persistent CELL can lack XCLC. Never invent (0,0).
                cell.kind = CellKind::ungridded_exterior;
                ++index.stats_.ungridded_cells;
            }
        }
        index.cells_.emplace(id, std::move(cell));
    });

    // Pass 3: link LAND and placed references through FormID-labeled GRUP ancestry.
    visit_active([&](FormId, const RecordLoc& loc, const data::Record& rec) {
        const bool land = rec.type == fourcc("LAND");
        const bool ref = rec.type == fourcc("REFR") || rec.type == fourcc("ACHR")
            || (rec.type==fourcc("ACRE") && index.bindings_[loc.plugin].plugin.header().format==data::PluginFormat::Oblivion);
        if (!land && !ref) return;
        auto cell = index.ancestor_form_id(loc, 6);
        if (!cell) { // tolerate files with an immediate cell-named subgroup.
            for (std::int32_t type : {8,9,10}) {
                cell = index.ancestor_form_id(loc,type);
                if (cell) break;
            }
        }
        if (!cell || !index.cells_.contains(cell)) {
            ++index.stats_.unmapped_children;
            return;
        }
        auto& children = index.children_[cell];
        if (land) {
            if (children.land) ++index.stats_.duplicate_land;
            children.land = loc; // source/load-order precedence; count ambiguity.
            ++index.stats_.land_records;
        } else {
            if (children.refs.size() == limits.max_children_per_cell)
                throw std::runtime_error("world import: per-cell reference index budget exhausted");
            children.refs.push_back(loc);
            ++index.stats_.reference_records;
        }
    });
    index.stats_.worlds = index.worlds_.size();
    index.stats_.cells = index.cells_.size();
    return index;
}

const Cell* Index::find_cell(FormId id) const noexcept {
    const auto it = cells_.find(id);
    return it == cells_.end() ? nullptr : &it->second;
}

const Cell* Index::find_exterior(FormId worldspace, CellGrid grid) const noexcept {
    const auto it = exterior_.find(CellKey{worldspace,grid});
    return it == exterior_.end() ? nullptr : find_cell(it->second);
}

std::vector<FormId> Index::ungridded_cells(FormId worldspace) const {
    std::vector<FormId> result;
    for (const auto& [id, cell] : cells_) {
        if (cell.worldspace == worldspace && cell.kind == CellKind::ungridded_exterior)
            result.push_back(id);
    }
    std::sort(result.begin(),result.end());
    return result;
}

std::optional<std::string> Index::resolve_model_path(FormId base) const {
    const auto it = winners_.find(base);
    if (!base || it == winners_.end()) return std::nullopt;
    const auto& loc = it->second;
    const auto& plugin = bindings_.at(loc.plugin).plugin;
    if (plugin.records().at(loc.record).deleted()) return std::nullopt;
    const auto payload = plugin.read_record(loc.record);
    const auto bytes = field_view(payload, fourcc("MODL"));
    if (bytes.empty()) return std::nullopt;
    auto model = copy_zstring(bytes, limits_.max_path_bytes);
    if (model.empty()) return std::nullopt;
    model = data::normalize_asset_path(model); // rejects traversal and absolutes
    if (!model.starts_with("meshes/")) model = "meshes/" + model;
    if (model.size() > limits_.max_path_bytes) malformed("normalized model path exceeds cap");
    if (!model.ends_with(".nif")) return std::nullopt;
    return model;
}

std::optional<std::string> Index::resolve_oblivion_land_texture_path(FormId base) const {
    const auto it=winners_.find(base);
    if(!base||it==winners_.end())return std::nullopt;
    const auto& loc=it->second;
    const auto& plugin=bindings_.at(loc.plugin).plugin;
    const auto& record=plugin.records().at(loc.record);
    if(record.deleted()||record.type!=fourcc("LTEX")||plugin.header().format!=data::PluginFormat::Oblivion)
        return std::nullopt;
    const auto payload=plugin.read_record(loc.record);
    const auto bytes=field_view(payload,fourcc("ICON"));
    if(bytes.empty())return std::nullopt;
    // Missing or unsafe texture paths must not be used as asset keys. Preserve
    // the normalized LTEX FormID in the layer even if its path is unavailable.
    try {
        auto path=copy_zstring(bytes,limits_.max_path_bytes);
        if(path.empty())return std::nullopt;
        path=data::normalize_asset_path(path);
        // Classic LTEX ICON is relative to the landscape texture directory.
        // Retain already-rooted mod paths and avoid redundant landscape prefix.
        if(path.starts_with("landscape/"))path="textures/"+path;
        else if(!path.starts_with("textures/"))path="textures/landscape/"+path;
        if(path.size()>limits_.max_path_bytes||!path.ends_with(".dds"))return std::nullopt;
        return path;
    } catch(const std::exception&) {
        return std::nullopt;
    }
}

Reference Index::read_reference(const RecordLoc& loc, FormId cell,
        std::unordered_map<FormId, std::optional<std::string>>& model_paths) const {
    const auto& plugin = bindings_.at(loc.plugin).plugin;
    const auto& rec = plugin.records().at(loc.record);
    const auto payload = plugin.read_record(loc.record);
    Reference ref;
    ref.id = required_form_id(loc.plugin, rec.form_id);
    ref.cell = cell;
    ref.type = rec.type;
    ref.flags = rec.flags;
    for (std::int32_t type : {8,9,10}) {
        if (ancestor_form_id(loc,type)) { ref.child_group_type = type; break; }
    }
    const auto name = field_view(payload,fourcc("NAME"));
    if (name.size() != 4) malformed("placed reference NAME is absent or not a FormID");
    const auto base_id=read_u32(name);
    if(auto mapped=normalize_form_id(loc.plugin,base_id))ref.base=*mapped;
    else malformed(form_id_error(loc.plugin,base_id,record_context(loc)+" field=NAME"));
    const auto transform = field_view(payload,fourcc("DATA"));
    if (transform.size() != 24) malformed("placed reference DATA is not six floats");
    ref.position_game_units = {finite_field(transform), finite_field(transform,4), finite_field(transform,8)};
    ref.rotation_radians = {finite_field(transform,12),finite_field(transform,16),finite_field(transform,20)};
    if (const auto* f = payload.find(fourcc("XSCL"))) {
        if (f->size != 4) malformed("placed reference XSCL size");
        ref.scale = finite_field(payload.view(*f));
        if (ref.scale <= 0.0f) malformed("placed reference XSCL must be positive");
    }
    const auto winner = winners_.find(ref.base);
    if (ref.base && winner != winners_.end()) {
        const auto& base = bindings_[winner->second.plugin].plugin.records()[winner->second.record];
        ref.base_type = base.type;
        ref.unresolved_base = base.deleted();
        // ACHR points to an actor base, whose actual body/equipment construction
        // is not a single placed static MODL. Do not pretend to render actors.
        if (!ref.unresolved_base && ref.type == fourcc("REFR")) {
            // Cache MODL lookup once per distinct base during this cell load.
            if (const auto found = model_paths.find(ref.base); found != model_paths.end())
                ref.model_path = found->second;
            else {
                ref.model_path = resolve_model_path(ref.base);
                model_paths.emplace(ref.base,ref.model_path);
            }
        }
    } else {
        ref.unresolved_base = true;
    }
    return ref;
}

std::optional<Terrain> Index::read_terrain(const RecordLoc& loc) {
    const auto& plugin = bindings_.at(loc.plugin).plugin;
    const auto& rec = plugin.records().at(loc.record);
    const auto payload = plugin.read_record(loc.record);
    const auto* vhgt = payload.find(fourcc("VHGT"));
    if (!vhgt) return std::nullopt; // no fabricated terrain for record without height bytes.
    Terrain terrain;
    terrain.id = required_form_id(loc.plugin, rec.form_id);
    terrain.heights_game_units = decode_vhgt(payload.view(*vhgt));
    if (const auto* f = payload.find(fourcc("VCLR"))) {
        auto bytes = payload.view(*f);
        if (bytes.size() != land_vertices * 3) {
            if(!limits_.allow_partial_preview)malformed("LAND VCLR size");
            ++stats_.skipped_texture_fields;note_diagnostic("omitted optional VCLR: "+record_context(loc)+" invalid size");
        } else {
            terrain.colors_rgb.emplace();
            std::copy(bytes.begin(),bytes.end(),terrain.colors_rgb->begin());
        }
    }
    if (const auto* f = payload.find(fourcc("VNML"))) {
        auto bytes = payload.view(*f);
        if (bytes.size() != land_vertices * 3) {
            if(!limits_.allow_partial_preview)malformed("LAND VNML size");
            ++stats_.skipped_texture_fields;note_diagnostic("omitted optional VNML: "+record_context(loc)+" invalid size");
        } else {
            terrain.normals_xyz.emplace();
            std::transform(bytes.begin(),bytes.end(),terrain.normals_xyz->begin(),
                           [](auto b) { return static_cast<std::int8_t>(signed_byte(b)); });
        }
    }
    if(plugin.header().format==data::PluginFormat::Oblivion) {
        const auto omit_textures=[&](std::string_view why) {
            terrain.base_textures={};terrain.overlay_textures.clear();terrain.texture_ids.clear();
            ++stats_.skipped_texture_fields;
            note_diagnostic("omitted malformed optional LAND texture metadata: "+record_context(loc)+"; "+std::string(why));
        };
        try {
        std::optional<std::size_t> current_overlay;
        std::size_t layers=0,alpha_total=0;
        std::unordered_map<FormId,std::optional<std::string>> textures;
        // Classic LAND stores BTXT/ATXT as 8 bytes: LTEX id, quad, unknown,
        // int16 layer index. VTXT entries are 8 bytes (u16 index, 2 unknown,
        // f32 opacity) and follow ATXT. This is metadata, not GPU blending.
        for(const auto& f:payload.fields) {
            if(f.type==fourcc("BTXT")||f.type==fourcc("ATXT")) {
                if(f.size!=8)malformed("classic LAND BTXT/ATXT size");
                if(++layers>limits_.max_land_layers)malformed("classic LAND texture layer budget");
                const auto bytes=payload.view(f);
                LandTextureLayer layer;
                const auto raw=read_u32(bytes);
                if(auto mapped=normalize_form_id(loc.plugin,raw))layer.texture=*mapped;
                else malformed(form_id_error(loc.plugin,raw,record_context(loc)+" field="+data::tag_string(f.type)));
                layer.quadrant=bytes[4];layer.unknown=bytes[5];
                if(layer.quadrant>=4)malformed("classic LAND texture quadrant index");
                const auto li=read_u16(bytes,6);
                layer.layer_index=static_cast<std::int16_t>(li<32768?static_cast<int>(li):static_cast<int>(li)-65536);
                if(const auto found=textures.find(layer.texture);found!=textures.end())layer.diffuse_path=found->second;
                else {
                    layer.diffuse_path=resolve_oblivion_land_texture_path(layer.texture);
                    textures.emplace(layer.texture,layer.diffuse_path);
                }
                if(f.type==fourcc("BTXT")) {
                    terrain.base_textures[layer.quadrant]=std::move(layer);
                    current_overlay.reset();
                } else {
                    current_overlay=terrain.overlay_textures.size();
                    terrain.overlay_textures.push_back(std::move(layer));
                }
            } else if(f.type==fourcc("VTXT")) {
                if(!current_overlay||f.size%8!=0)malformed("classic LAND VTXT without valid ATXT or size");
                const auto count=static_cast<std::size_t>(f.size/8);
                if(count>limits_.max_land_alpha_samples-alpha_total)malformed("classic LAND alpha sample budget");
                alpha_total+=count;
                auto& alpha=terrain.overlay_textures[*current_overlay].alpha;
                const auto bytes=payload.view(f);
                alpha.reserve(alpha.size()+count);
                for(std::size_t p=0;p<bytes.size();p+=8) {
                    const auto vertex=read_u16(bytes,p);
                    if(vertex>=17*17)malformed("classic LAND alpha vertex index");
                    alpha.push_back({vertex,read_u16(bytes,p+2),finite_field(bytes,p+4)});
                }
            } else if(f.type==fourcc("VTEX")) {
                if(f.size%4!=0)malformed("classic LAND VTEX size");
                const auto count=static_cast<std::size_t>(f.size/4);
                if(count>limits_.max_land_texture_ids-terrain.texture_ids.size())malformed("classic LAND VTEX budget");
                const auto bytes=payload.view(f);
                for(std::size_t p=0;p<bytes.size();p+=4) {
                    const auto raw=read_u32(bytes,p);
                    if(auto mapped=normalize_form_id(loc.plugin,raw))terrain.texture_ids.push_back(*mapped);
                    else malformed(form_id_error(loc.plugin,raw,record_context(loc)+" field=VTEX"));
                }
                current_overlay.reset();
            }
        }
        } catch(const WorldFormatError& e) {
            if(!limits_.allow_partial_preview)throw;
            omit_textures(e.what());
        } catch(const data::DataError& e) {
            if(!limits_.allow_partial_preview||!recoverable_data_error(e))throw;
            omit_textures(e.what());
        }
    }
    return terrain;
}

std::shared_ptr<const CellData> Index::load_cell(FormId cell_id) {
    const auto cell = find_cell(cell_id);
    if (!cell) malformed("requested CELL FormID missing");
    if (auto hit = cache_.find(cell_id); hit != cache_.end()) {
        ++cache_stats_.hits;
        hit->second.stamp = ++clock_;
        return hit->second.snapshot;
    }
    ++cache_stats_.misses;
    auto result = std::make_shared<CellData>();
    result->cell = *cell;
    if (const auto children = children_.find(cell_id); children != children_.end()) {
        if (children->second.land) {
            const auto loc=*children->second.land;
            try { result->terrain=read_terrain(loc); }
            catch(const WorldFormatError& e) {
                if(!limits_.allow_partial_preview)throw;
                ++stats_.skipped_bad_world_records;note_diagnostic("omitted invalid LAND: "+record_context(loc)+"; "+e.what());
            } catch(const data::DataError& e) {
                if(!limits_.allow_partial_preview||!recoverable_data_error(e))throw;
                ++stats_.skipped_bad_world_records;note_diagnostic("omitted invalid LAND payload: "+record_context(loc)+"; "+e.what());
            }
        }
        result->references.reserve(children->second.refs.size());
        std::unordered_map<FormId, std::optional<std::string>> model_paths;
        for (const auto& loc : children->second.refs) {
            try { result->references.push_back(read_reference(loc,cell_id,model_paths)); }
            catch(const WorldFormatError& e) {
                if(!limits_.allow_partial_preview)throw;
                ++stats_.skipped_malformed_references;note_diagnostic("omitted malformed placed reference: "+record_context(loc)+"; "+e.what());
            } catch(const data::DataError& e) {
                if(!limits_.allow_partial_preview||!recoverable_data_error(e))throw;
                ++stats_.skipped_malformed_references;note_diagnostic("omitted malformed reference payload: "+record_context(loc)+"; "+e.what());
            }
        }
    }
    const auto ref_count = result->references.size();
    if (limits_.max_cached_cells != 0 && ref_count <= limits_.max_cached_references) {
        while (!cache_.empty() && (cache_.size() >= limits_.max_cached_cells
                || ref_count > limits_.max_cached_references - cached_references_)) {
            const auto old = std::min_element(cache_.begin(),cache_.end(),[](const auto& a, const auto& b) {
                return a.second.stamp < b.second.stamp;
            });
            cached_references_ -= old->second.snapshot->references.size();
            cache_.erase(old);
            ++cache_stats_.evictions;
        }
        cache_.emplace(cell_id,Cached{result,++clock_});
        cached_references_ += ref_count;
    }
    return result;
}

StreamWindow Index::stream_window(FormId worldspace, CellGrid center, std::uint32_t radius) {
    if (radius > limits_.max_radius) malformed("stream radius exceeds configured cap");
    using Coord = std::int64_t;
    struct Candidate { FormId id; Coord distance; CellGrid grid; };
    std::vector<Candidate> candidates;
    for (Coord dy = -static_cast<Coord>(radius); dy <= radius; ++dy) {
        for (Coord dx = -static_cast<Coord>(radius); dx <= radius; ++dx) {
            const Coord x = static_cast<Coord>(center.x) + dx;
            const Coord y = static_cast<Coord>(center.y) + dy;
            if (x < std::numeric_limits<std::int32_t>::min() || x > std::numeric_limits<std::int32_t>::max()
                || y < std::numeric_limits<std::int32_t>::min() || y > std::numeric_limits<std::int32_t>::max())
                continue;
            const CellGrid grid{static_cast<std::int32_t>(x),static_cast<std::int32_t>(y)};
            if (const Cell* cell = find_exterior(worldspace,grid))
                candidates.push_back({cell->id, std::abs(dx)+std::abs(dy),grid});
        }
    }
    std::sort(candidates.begin(),candidates.end(),[](const Candidate& a,const Candidate& b) {
        return std::tie(a.distance,a.grid.y,a.grid.x,a.id) < std::tie(b.distance,b.grid.y,b.grid.x,b.id);
    });
    StreamWindow result;
    result.cells.reserve(std::min(limits_.max_stream_cells,candidates.size()));
    for (const auto& c : candidates) {
        if (result.cells.size() >= limits_.max_stream_cells) {
            result.cell_budget_exhausted = true;
            break;
        }
        const auto child = children_.find(c.id);
        const auto count = child == children_.end() ? 0u : child->second.refs.size();
        if (count > limits_.max_stream_references - result.total_references) {
            result.reference_budget_exhausted = true;
            break;
        }
        result.cells.push_back(load_cell(c.id));
        result.total_references += count;
    }
    return result;
}

std::optional<float> Index::sample_height(FormId worldspace, Vec3 p) {
    const auto grid = grid_at(p, limits_.game_units_per_meter);
    const auto cell = find_exterior(worldspace,grid);
    if (!cell) return std::nullopt;
    const auto snap = load_cell(cell->id);
    if (!snap->terrain) return std::nullopt;
    const double units=limits_.game_units_per_meter;
    const double px=static_cast<double>(p.x)*units-static_cast<double>(grid.x)*cell_game_units;
    const double py=-static_cast<double>(p.z)*units-static_cast<double>(grid.y)*cell_game_units;
    // grid_at snaps emitted round-off cell edges; clamp this tiny discrepancy.
    const auto local_x=static_cast<float>(std::clamp(px,0.0,static_cast<double>(cell_game_units)));
    const auto local_y=static_cast<float>(std::clamp(py,0.0,static_cast<double>(cell_game_units)));
    const auto height=sample_terrain_height(*snap->terrain,local_x,local_y);
    return height ? std::optional<float>(checked_float(*height/units)) : std::nullopt;
}

CacheStats Index::cache_stats() const noexcept {
    auto result = cache_stats_;
    result.cells = cache_.size();
    result.references = cached_references_;
    return result;
}

void Index::clear_cache() noexcept {
    cache_.clear();
    cached_references_ = 0;
    clock_ = 0;
}
} // namespace sky::world
