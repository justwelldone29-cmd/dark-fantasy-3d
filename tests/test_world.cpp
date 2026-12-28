#include "sky/world.hpp"

#include <algorithm>
#include <bit>
#include <chrono>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <limits>
#include <stdexcept>
#include <string_view>

namespace fs = std::filesystem;
using namespace sky;
using namespace sky::world;
using sky::data::fourcc;
using Bytes = sky::data::Bytes;

namespace {
unsigned checks = 0;
void check(bool value, std::string_view label) {
    ++checks;
    if (!value) throw std::runtime_error(std::string("failed: ") + std::string(label));
}
template<class F> void rejects(F&& operation, std::string_view label) {
    bool rejected = false;
    try { operation(); } catch (const std::exception&) { rejected = true; }
    check(rejected,label);
}
bool near(float a,float b) { return std::abs(a-b) < 0.0001f; }

struct TempDirectory {
    fs::path path = fs::temp_directory_path() /
        ("sky-world-tests-" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
    TempDirectory() { fs::create_directories(path); }
    ~TempDirectory() { std::error_code e; fs::remove_all(path,e); }
};

void u16(Bytes& b, std::uint16_t v) {
    b.push_back(static_cast<std::uint8_t>(v));b.push_back(static_cast<std::uint8_t>(v>>8));
}
void u32(Bytes& b,std::uint32_t v) {
    for(unsigned i=0;i<4;i++) b.push_back(static_cast<std::uint8_t>(v>>(8*i)));
}
void f32(Bytes& b,float v) { u32(b,std::bit_cast<std::uint32_t>(v)); }
void cat(Bytes& b,const Bytes& a) { b.insert(b.end(),a.begin(),a.end()); }
Bytes str(std::string_view s) { Bytes a(s.begin(),s.end());a.push_back(0);return a; }
void sub(Bytes& b,std::uint32_t t,const Bytes& x) {
    u32(b,t);u16(b,static_cast<std::uint16_t>(x.size()));cat(b,x);
}
Bytes rec(std::uint32_t tag,std::uint32_t id,const Bytes& body,std::uint32_t flags=0) {
    Bytes b;u32(b,tag);u32(b,static_cast<std::uint32_t>(body.size()));u32(b,flags);
    u32(b,id);u32(b,0);u16(b,44);u16(b,0);cat(b,body);return b;
}
Bytes group(std::uint32_t tag,std::int32_t type,const Bytes& body) {
    Bytes b;u32(b,fourcc("GRUP"));u32(b,static_cast<std::uint32_t>(body.size()+24));
    u32(b,tag);u32(b,std::bit_cast<std::uint32_t>(type));u32(b,0);u32(b,0);cat(b,body);return b;
}
Bytes header(std::string_view master={},std::uint32_t flags=0) {
    Bytes body,hed;f32(hed,1.7f);u32(hed,32);u32(hed,0x500);sub(body,fourcc("HEDR"),hed);
    if (!master.empty()) { sub(body,fourcc("MAST"),str(master));sub(body,fourcc("DATA"),Bytes(8,0)); }
    return rec(fourcc("TES4"),0,body,flags);
}
Bytes cell(std::uint32_t id,std::optional<CellGrid> grid,bool interior=false) {
    Bytes p;sub(p,fourcc("DATA"),Bytes{static_cast<std::uint8_t>(interior),0});
    if (grid) {
        Bytes xy;u32(xy,std::bit_cast<std::uint32_t>(grid->x));u32(xy,std::bit_cast<std::uint32_t>(grid->y));
        u32(xy,2);sub(p,fourcc("XCLC"),xy);
    }
    return rec(fourcc("CELL"),id,p);
}
Bytes land(std::uint32_t id,float height,bool deleted=false) {
    Bytes p,delta;f32(delta,height/8);delta.resize(4+land_vertices+3,0);
    if (!deleted)sub(p,fourcc("VHGT"),delta);
    return rec(fourcc("LAND"),id,p,deleted?0x20u:0);
}
Bytes model(std::uint32_t id,std::string_view name) {
    Bytes p;sub(p,fourcc("MODL"),str(name));return rec(fourcc("STAT"),id,p);
}
Bytes ref(std::uint32_t id,std::uint32_t base,float px,std::uint32_t flags=0,std::uint32_t tag=fourcc("REFR")) {
    Bytes p,f,t;u32(f,base);sub(p,fourcc("NAME"),f);
    f32(t,px);f32(t,12);f32(t,5);f32(t,0);f32(t,0);f32(t,0);
    sub(p,fourcc("DATA"),t);return rec(tag,id,p,flags);
}
fs::path write(const fs::path& path,const Bytes& b) {
    std::ofstream out(path,std::ios::binary|std::ios::trunc);
    out.write(reinterpret_cast<const char*>(b.data()),static_cast<std::streamsize>(b.size()));
    if(!out)throw std::runtime_error("test fixture write failed");
    return path;
}
std::vector<data::Plugin> load(const fs::path& a,const fs::path& b) {
    std::vector<data::Plugin> v;
    v.push_back(data::Plugin::open(a));v.push_back(data::Plugin::open(b));return v;
}

void test_heights_coords() {
    Bytes deltas;f32(deltas,10);deltas.resize(4+land_vertices+3,0);
    deltas[4]=127;deltas[5]=128;deltas[6]=255;deltas[4+land_side]=254;
    const auto h=decode_vhgt(deltas);
    check(h[0]==1096,"signed positive gradient");
    check(h[1]==72,"signed negative -128 gradient");
    check(h[2]==64,"signed negative -1 gradient");
    check(h[33]==1080,"row starts from previous first column, not previous last");
    check(h[34]==1080,"within next row");
    Terrain patch;
    patch.heights_game_units[0]=10;patch.heights_game_units[1]=20;
    patch.heights_game_units[33]=30;patch.heights_game_units[34]=100;
    check(sample_terrain_height(patch,32,32)==17.5f,"first half-triangle height");
    check(sample_terrain_height(patch,96,96)==62.5f,"second half-triangle height");
    check(sample_terrain_height(patch,64,64)==25,"triangle diagonal continuous");
    check(!sample_terrain_height(patch,-0.01f,0),"outside terrain sample");
    check(sample_terrain_height(patch,4096,4096)==0,"last terrain sample");
    rejects([&]{(void)decode_vhgt(std::span(deltas).first(100));},"short VHGT");
    Bytes nan;f32(nan,std::numeric_limits<float>::quiet_NaN());nan.resize(deltas.size());
    rejects([&]{(void)decode_vhgt(nan);},"nonfinite VHGT offset");
    Bytes huge;f32(huge,std::numeric_limits<float>::max());huge.resize(deltas.size());
    rejects([&]{(void)decode_vhgt(huge);},"height float overflow");
    const auto p=to_engine_position({70,140,210});
    check(near(p.x,1)&&near(p.y,3)&&near(p.z,-2),"TES Z-up -> engine Y-up");
    check(grid_at({0,0,0})==CellGrid{0,0},"origin");
    check(grid_at({-0.01f,0,0.01f})==CellGrid{-1,-1},"negative floor");
    const auto edge=cell_size_meters();
    check(grid_at({edge,0,-edge})==CellGrid{1,1},"rounded exact cell edge");
    check(grid_at({std::nextafter(edge,0.f),0,-std::nextafter(edge,0.f)})==CellGrid{0,0},"point just below edge");
    rejects([&]{(void)grid_at({std::numeric_limits<float>::infinity(),0,0});},"nonfinite position");
    rejects([&]{(void)to_engine_position({1,1,1},0);},"bad units");
    std::array<Vertex,1> verts{Vertex{{1,0,0},{.2f,.3f,.4f}}};
    Reference placement;placement.position_game_units={70,140,210};placement.scale=2;
    transform_imported_vertices(verts,placement);
    check(near(verts[0].position.x,3)&&near(verts[0].position.y,3)&&near(verts[0].position.z,-2),"scale+translation");
    verts[0].position={1,0,0};placement.scale=1;placement.position_game_units={};placement.rotation_radians.z=1.57079632679f;
    transform_imported_vertices(verts,placement);
    check(near(verts[0].position.x,0)&&near(verts[0].position.z,-1),"axis-converted test rotation");
    check(near(verts[0].color.y,.3f),"placement preserves color");
    placement.scale=0;rejects([&]{transform_imported_vertices(verts,placement);},"invalid placement scale");
}

void test_fixture(const fs::path& dir, fs::path& base) {
    base=write_probe_fixture(dir);
    check(write_probe_fixture(dir)==base,"repeat fixture reuses exact bytes");
    auto i=Index::build(data::Plugin::open(base));
    check(i.stats().worlds==1&&i.stats().cells==1&&i.stats().land_records==1&&i.stats().reference_records==1,"fixture index");
    auto c=i.find_exterior(0x100,{0,0});
    check(c&&c->id==0x101&&c->kind==CellKind::exterior,"exterior hierarchy");
    check(!i.find_exterior(0x100,{3,3}),"no fabricated cells");
    check(i.find_cell(0x101)&&i.worldspaces().at(0x100).parent==0,"metadata");
    check(i.worldspaces().at(0x100).default_water_height_game_units==-64.0f,"WRLD defaults");
    auto snap=i.load_cell(0x101);
    check(snap->terrain&&snap->terrain->id==0x102,"LAND association via GRUP label");
    const auto h=snap->terrain->heights_game_units;
    check(h[0]==108&&h[1]==124&&h[2]==116&&h[33]==92,"fixture VHGT decoded");
    check(snap->references.size()==1,"linked REFR");
    const auto& r=snap->references.front();
    check(r.id==0x104&&r.base==0x103&&r.cell==0x101&&!r.unresolved_base,"REFR base identity");
    check(r.model_path=="meshes/test/probe.nif","model path bridge");
    check(r.position_game_units.x==128&&r.scale==1&&r.child_group_type==9,"REFR transform/temporary group");
    SceneFrame frame;
    append_terrain_mesh(*snap->terrain,*snap->cell.grid,frame);
    check(frame.vertices.size()==1089&&frame.indices.size()==6144,"decoded terrain geometry counts");
    check(near(frame.vertices[0].position.y,108.0f/70)&&near(frame.vertices[1].position.x,128.0f/70),"terrain coordinate values");
    check(near(frame.vertices[33].position.z,-128.0f/70),"terrain engine axes");
    check(near(frame.vertices[0].color.x,128.0f/255)&&near(frame.vertices[0].color.y,64.0f/255),"actual VCLR data");
    check(frame.indices[0]==0&&frame.indices[1]==1&&frame.indices[2]==33,"up-facing triangle winding");
    append_terrain_mesh(*snap->terrain,{-1,1},frame);
    check(frame.indices[6144]==1089&&near(frame.vertices[1089].position.x,-4096.0f/70),"multiple cell mesh append and index base");
    rejects([&]{append_terrain_mesh(*snap->terrain,{0,0},frame,70,2000);},"mesh budget");
    auto stream=i.stream_window(0x100,{0,0},1);
    check(stream.cells.size()==1&&stream.total_references==1,"bounded stream only imported cells");
    check(i.cache_stats().hits==1&&i.cache_stats().misses==1&&i.cache_stats().cells==1&&i.cache_stats().references==1,"cache hit/miss");
    auto height=i.sample_height(0x100,{0,0,0});
    check(height&&near(*height,108.0f/70),"streamed actual terrain height in metres");
    check(!i.sample_height(0x100,{1000,0,0}),"height no data");

    auto empty=i.stream_window(0x100,{2,2},1);
    check(empty.cells.empty(),"missing data not generated");
    rejects([&]{(void)i.stream_window(0x100,{0,0},100);},"radius cap");
    rejects([&]{(void)i.load_cell(0xffff);},"missing cell");
    i.clear_cache();
    check(i.cache_stats().cells==0&&i.cache_stats().references==0&&snap->cell.id==0x101,"retained immutable snapshot after cache clear");
}

void test_load_order(const fs::path& dir,const fs::path& base) {
    Bytes p=header("SKY_WORLD_PROBE.ESP");
    Bytes mb=model(0x103,"Meshes\\Test\\OverRide.NIF");
    cat(mb,model(0x01000304,"test/Second.NIF"));
    cat(p,group(fourcc("STAT"),0,mb));
    // Metadata may be omitted from a patch whose group refers to a master CELL.
    Bytes current=land(0x102,0,true);cat(current,ref(0x104,0x103,777,0x800));
    Bytes wb=group(0x101,6,group(0x101,9,current));
    // A genuinely new exterior cell in the patch uses local index 1 (self).
    const std::uint32_t new_cell=0x01000300;
    cat(wb,cell(new_cell,CellGrid{-1,0}));
    Bytes newer=land(0x01000301,400);cat(newer,ref(0x01000302,0x999,0));
    cat(newer,ref(0x01000303,0x01000304,100));
    cat(newer,ref(0x01000305,0x01000304,100,0,fourcc("ACHR")));
    cat(wb,group(new_cell,6,group(new_cell,9,newer)));
    cat(wb,cell(0x01000310,std::nullopt)); // WRLD's ungridded/persistent CELL.
    cat(wb,group(0x01000999,6,group(0x01000999,9,ref(0x01000340,0x103,0))));
    cat(p,group(fourcc("WRLD"),0,group(0x100,1,wb)));
    cat(p,group(fourcc("CELL"),0,group(1,2,group(1,3,cell(0x01000320,std::nullopt,true)))));
    const auto patch=write(dir/"patch.esp",p);
    Limits lim;lim.max_cached_cells=1;lim.max_stream_cells=1;
    auto i=Index::build(load(base,patch),lim);
    check(i.normalize_form_id(1,0x103)==0x103,"master normalized");
    check(i.normalize_form_id(1,0x01000300)==new_cell,"self normalized");
    check(!i.normalize_form_id(1,0x02000300),"invalid local slot");
    check(i.stats().overrides==3&&i.stats().deleted_winners==1&&i.stats().unmapped_children==1,"winner statistics");
    check(i.stats().worlds==1&&i.stats().cells==4&&i.stats().ungridded_cells==1&&i.stats().interior_cells==1,"cell kinds");
    check(i.find_exterior(0x100,{-1,0})->id==new_cell,"negative explicit grid");
    check(i.find_cell(0x01000320)->kind==CellKind::interior,"interior typed");
    check(i.ungridded_cells(0x100)==std::vector<FormId>{0x01000310},"persistent/no XCLC not assigned synthetic (0,0)");
    auto s0=i.load_cell(0x101);
    check(!s0->terrain,"deleted LAND suppresses original");
    check(s0->references.size()==1&&s0->references[0].initially_disabled()&&s0->references[0].position_game_units.x==777,"reference override");
    check(s0->references[0].model_path=="meshes/test/override.nif","model base override/case normalization");
    auto s1=i.load_cell(new_cell);
    check(s1->terrain&&s1->terrain->heights_game_units.back()==400,"new land from plugin");
    check(s1->references.size()==3&&s1->references[0].unresolved_base&&!s1->references[0].model_path,"missing base unresolved");
    check(s1->references[1].base==0x01000304&&s1->references[1].model_path=="meshes/test/second.nif","self base resolution");
    check(s1->references[2].type==fourcc("ACHR")&&!s1->references[2].model_path,"actor not fabricated as static mesh");
    check(i.cache_stats().evictions==1&&i.cache_stats().cells==1,"least recently used bounded cache");
    check(s0->cell.id==0x101,"evicted caller snapshot still valid");
    const auto w=i.stream_window(0x100,{0,0},1);
    check(w.cells.size()==1&&w.cells[0]->cell.id==0x101&&w.cell_budget_exhausted&&i.cache_stats().evictions==2,"near-first streaming cell cap");
    Limits refs;refs.max_stream_references=1;
    auto j=Index::build(load(base,patch),refs);
    const auto limited=j.stream_window(0x100,{0,0},1);
    check(limited.cells.size()==1&&limited.reference_budget_exhausted,"preflight reference cap");
    Limits cache;cache.max_cached_references=2;
    auto k=Index::build(load(base,patch),cache);
    (void)k.load_cell(0x101);(void)k.load_cell(new_cell);
    check(k.cache_stats().references==1&&k.cache_stats().cells==1,"oversized snapshot not cached");
    (void)k.load_cell(new_cell);
    check(k.cache_stats().misses==3,"oversized snapshot read afresh");

    rejects([&]{(void)Index::build(load(patch,base));},"dependency order");
    rejects([&]{(void)Index::build(data::Plugin::open(patch));},"missing master");
    const auto light=write(dir/"light.esp",header({},0x200));
    rejects([&]{(void)Index::build(data::Plugin::open(light));},"ESL explicitly unsupported");
    Bytes bad=header("sky_world_probe.esp");cat(bad,group(fourcc("STAT"),0,model(0x103,"..\\outside.nif")));
    auto path=write(dir/"traversal.esp",bad);
    auto unsafe=Index::build(load(base,path));
    rejects([&]{(void)unsafe.load_cell(0x101);},"traversal MODL rejected before asset import");
    Limits tiny; tiny.max_records=2;
    rejects([&]{(void)Index::build(data::Plugin::open(base),tiny);},"index cap");
}
} // namespace

int main() {
    try {
        TempDirectory dir;
        fs::path base;
        test_heights_coords();
        test_fixture(dir.path,base);
        test_load_order(dir.path,base);
        std::cout << "world: " << checks << " checks passed (synthetic TES5 fixtures only)\n";
        return 0;
    } catch (const std::exception& e) {
        std::cerr << "world after " << checks << " checks: " << e.what() << '\n';
        return 1;
    }
}
