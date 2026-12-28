#include "sky/world.hpp"

#include <algorithm>
#include <bit>
#include <chrono>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <limits>
#include <set>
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
bool same(Vec3 a,Vec3 b) { return a.x==b.x&&a.y==b.y&&a.z==b.z; }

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
Bytes rec(std::uint32_t tag,std::uint32_t id,const Bytes& body,std::uint32_t flags=0,bool classic=false) {
    Bytes b;u32(b,tag);u32(b,static_cast<std::uint32_t>(body.size()));u32(b,flags);
    u32(b,id);u32(b,0);if(!classic){u16(b,44);u16(b,0);}cat(b,body);return b;
}
Bytes group(std::uint32_t tag,std::int32_t type,const Bytes& body,bool classic=false) {
    Bytes b;u32(b,fourcc("GRUP"));u32(b,static_cast<std::uint32_t>(body.size()+(classic?20:24)));
    u32(b,tag);u32(b,std::bit_cast<std::uint32_t>(type));u32(b,0);if(!classic)u32(b,0);cat(b,body);return b;
}
Bytes header(std::string_view master={},std::uint32_t flags=0,bool classic=false) {
    Bytes body,hed;f32(hed,classic?1.f:1.7f);u32(hed,32);u32(hed,0x500);sub(body,fourcc("HEDR"),hed);
    if (!master.empty()) { sub(body,fourcc("MAST"),str(master));sub(body,fourcc("DATA"),Bytes(8,0)); }
    return rec(fourcc("TES4"),0,body,flags,classic);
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
    verts[0].position={1,0,0};verts[0].normal={1,0,0};verts[0].uv={.25f,.75f};
    placement.scale=1;placement.position_game_units={};placement.rotation_radians.z=1.57079632679f;
    transform_imported_vertices(verts,placement);
    check(near(verts[0].position.x,0)&&near(verts[0].position.z,-1),"axis-converted test rotation");
    check(near(verts[0].color.y,.3f),"placement preserves color");
    check(near(verts[0].normal.x,0)&&near(verts[0].normal.y,0)&&near(verts[0].normal.z,-1),"placement rotates normal in engine axes");
    check(verts[0].uv==std::array<float,2>{.25f,.75f},"placement preserves UV");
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
    const auto n=frame.vertices[0].normal;
    // At M1 south-west corner dx=+16/128, dy=-16/128, so slope normal (-.125,1,-.125).
    check(near(n.x/n.y,-.125f)&&near(n.z/n.y,-.125f),"derived one-sided height normal");
    check(near(frame.vertices[1].uv[0],128.0f/terrain_probe_texture_repeat_game_units),"terrain UV repeat in game units");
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

void test_terrain_probe(const fs::path& dir) {
    // Isolated imported normal test: signed native XYZ->normalized engine axes.
    Terrain slope;
    for (std::size_t row=0;row<land_side;++row) for (std::size_t col=0;col<land_side;++col)
        slope.heights_game_units[row*land_side+col]=32.0f*static_cast<float>(row)+64.0f*static_cast<float>(col);
    slope.normals_xyz.emplace();
    (*slope.normals_xyz)[0]=-3;(*slope.normals_xyz)[1]=4;(*slope.normals_xyz)[2]=12;
    SceneFrame normals;append_terrain_mesh(slope,{0,0},normals);
    const auto n=normals.vertices[0].normal;
    check(near(n.x,-3.f/13)&&near(n.y,12.f/13)&&near(n.z,-4.f/13),"decoded signed VNML normalized in engine axes");
    const auto derived=normals.vertices[land_side+1].normal;
    check(near(derived.x/derived.y,-.5f)&&near(derived.z/derived.y,.25f),"zero VNML falls back to interior height derivative");
    check(near(std::hypot(derived.x,derived.y,derived.z),1.f),"derived unit normal");

    const auto path=write_terrain_probe_fixture(dir);
    check(path.filename()=="sky_terrain_probe.esp"&&write_terrain_probe_fixture(dir)==path,"M2 fixture deterministic exact reuse");
    auto plugin=data::Plugin::open(path);
    check(plugin.records().size()==20&&plugin.groups().size()==28,"3x3 record and group framing");
    check(plugin.header().declared_record_count==plugin.records().size()-1+plugin.groups().size(),"HEDR record/group count");
    check(std::count_if(plugin.groups().begin(),plugin.groups().end(),[](const auto& g){return g.type==4&&g.label==0xffffffffu;})==1,"negative exterior group packed label");
    auto index=Index::build(std::move(plugin));
    check(index.stats().worlds==1&&index.stats().cells==9&&index.stats().exterior_cells==9&&index.stats().land_records==9&&index.stats().reference_records==0,"only 9 imported CELL/LAND records and no placed objects");
    auto window=index.stream_window(terrain_probe_world,{0,0},1);
    check(window.cells.size()==9&&window.total_references==0&&!window.cell_budget_exhausted&&!window.reference_budget_exhausted,"all nine technical cells streamed in radius one");
    check(window.cells.front()->cell.grid==CellGrid{0,0}&&window.cells.front()->cell.id==0x209,"near-first central cell");
    check(index.cache_stats().cells==9&&index.cache_stats().misses==9,"nine cells cached after stream");
    check(index.stream_window(terrain_probe_world,{2,0},1).cells.size()==3,"outside edge streams only extant imported strip");
    check(index.stream_window(terrain_probe_world,{3,3},1).cells.empty(),"no invented exterior outside imported bounds");
    check(!index.sample_height(terrain_probe_world,{1000,0,1000}),"outside terrain sample absent");

    SceneFrame frame;
    std::array<std::size_t,9> offsets{};
    std::array<std::shared_ptr<const CellData>,9> cells{};
    for (const auto& c:window.cells) {
        const auto g=*c->cell.grid;
        const auto k=static_cast<std::size_t>((g.y+1)*3+(g.x+1));
        check(c->cell.id==0x201+2*k&&c->terrain&&c->terrain->id==c->cell.id+1&&c->terrain->normals_xyz&&c->references.empty(),"each CELL owns actual LAND and VNML");
        offsets[k]=frame.vertices.size();cells[k]=c;
        append_terrain_mesh(*c->terrain,g,frame);
    }
    check(frame.vertices.size()==9*1089&&frame.indices.size()==9*6144,"3x3 geometry exact counts");
    check(*std::max_element(frame.indices.begin(),frame.indices.end())==frame.vertices.size()-1,"9-cell indices bounded and rebased");
    float minx=std::numeric_limits<float>::max(),maxx=-minx,minz=minx,maxz=maxx,miny=minx,maxy=maxx;
    bool unit_normals=true,white=true;
    for(const auto& v:frame.vertices) {
        minx=std::min(minx,v.position.x);maxx=std::max(maxx,v.position.x);
        miny=std::min(miny,v.position.y);maxy=std::max(maxy,v.position.y);
        minz=std::min(minz,v.position.z);maxz=std::max(maxz,v.position.z);
        unit_normals=unit_normals&&near(std::hypot(v.normal.x,v.normal.y,v.normal.z),1.f)&&v.normal.y>0;
        white=white&&same(v.color,{1,1,1});
    }
    const auto cell_m=cell_size_meters();
    check(near(minx,-cell_m)&&near(maxx,2*cell_m)&&near(minz,-2*cell_m)&&near(maxz,cell_m),"negative and positive mesh world bounds");
    check(near(miny,-472.f/70)&&near(maxy,3024.f/70)&&maxy-miny>40.f,"varied synthetic hill and basin range");
    check(unit_normals&&white,"all emitted normals unit length/upwards; neutral absent VCLR");
    const auto equal_edge=[&](std::size_t a,std::size_t ai,std::size_t b,std::size_t bi) {
        const auto& av=frame.vertices[offsets[a]+ai];const auto& bv=frame.vertices[offsets[b]+bi];
        return cells[a]->terrain->heights_game_units[ai]==cells[b]->terrain->heights_game_units[bi]
            &&same(av.position,bv.position)&&same(av.normal,bv.normal)&&same(av.color,bv.color)&&av.uv==bv.uv;
    };
    for (std::size_t row=0;row<3;++row) for(std::size_t col=0;col<3;++col) {
        const std::size_t k=row*3+col;
        if(col+1<3) {
            bool continuous=true;
            for(std::size_t i=0;i<land_side;++i)continuous=continuous&&equal_edge(k,i*land_side+land_side-1,k+1,i*land_side);
            check(continuous,"all 33 shared X edge positions, heights, normals, UVs exactly continuous");
        }
        if(row+1<3) {
            bool continuous=true;
            for(std::size_t i=0;i<land_side;++i)continuous=continuous&&equal_edge(k,(land_side-1)*land_side+i,k+3,i);
            check(continuous,"all 33 shared Y edge positions, heights, normals, UVs exactly continuous");
        }
    }
    const auto center=index.sample_height(terrain_probe_world,{cell_m*.5f,0,-cell_m*.5f});
    check(center&&*center<-5.f,"central depression sampled from imported terrain");
    Limits limited;limited.max_stream_cells=4;limited.max_cached_cells=2;
    auto bounded=Index::build(data::Plugin::open(path),limited);
    const auto budget=bounded.stream_window(terrain_probe_world,{0,0},1);
    check(budget.cells.size()==4&&budget.cell_budget_exhausted&&bounded.cache_stats().cells==2&&bounded.cache_stats().evictions==2,"bounded M2 near-first window and LRU");
    check(budget.cells.front()->terrain.has_value(),"caller retains streamed terrain after LRU eviction");
    const auto collision_dir=dir/"occupied";fs::create_directories(collision_dir);
    const auto occupied=write(collision_dir/"sky_terrain_probe.esp",Bytes{1,2,3});
    rejects([&]{(void)write_terrain_probe_fixture(collision_dir);},"M2 fixture does not overwrite unknown data");
    check(fs::file_size(occupied)==3,"occupied file unchanged");
}

void test_location_probe(const fs::path& dir) {
    const auto path=write_location_probe_fixture(dir);
    check(path.filename()=="sky_location_probe.esm"&&write_location_probe_fixture(dir)==path,"M3 ESM deterministic repeat");
    auto plugin=data::Plugin::open(path);
    check(plugin.header().master()&&plugin.header().has_hedr&&plugin.header().next_object_id==0x544,"M3 ESM header/next ID");
    check(plugin.records().size()==207&&plugin.groups().size()==29&&plugin.header().declared_record_count==235,"M3 record/group framing and HEDR count");
    auto index=Index::build(std::move(plugin));
    check(index.stats().worlds==1&&index.stats().cells==9&&index.stats().land_records==9&&index.stats().reference_records==184,"M3 imported record counts");
    const auto window=index.stream_window(location_probe_world,{0,0},1);
    check(window.cells.size()==9&&window.total_references==184&&!window.reference_budget_exhausted&&!window.cell_budget_exhausted,"M3 streamed all connected cells and references");
    std::array<std::shared_ptr<const CellData>,9> cells{};
    std::array<std::size_t,9> offsets{};
    std::set<FormId> ids;
    std::array<unsigned,3> counts{};
    SceneFrame frame;
    bool resolved=true,grounded=true,cell_coords=true,scale=true,route_clear=true;
    // Independent straight segments approximate the original fixed-point curved
    // route (maximum deviation below one LAND interval). Check clearance to that
    // corridor and grade along it using *decoded* heights, not fixture formula.
    constexpr std::array<std::array<float,2>,5> waypoints{{{11,-16},{20,0},{23,16},{18,32},{9,48}}};
    const auto distance_to_route=[](float x,float y) {
        float distance=std::numeric_limits<float>::max();
        const auto points=std::array<std::array<float,2>,7>{{{9,-36},{11,-16},{20,0},{23,16},{18,32},{9,48},{13,68}}};
        for(std::size_t i=1;i<points.size();++i) {
            const auto a=points[i-1],b=points[i];
            const float dx=b[0]-a[0],dy=b[1]-a[1];
            const float t=std::clamp(((x-a[0])*dx+(y-a[1])*dy)/(dx*dx+dy*dy),0.f,1.f);
            distance=std::min(distance,std::hypot(x-(a[0]+t*dx),y-(a[1]+t*dy)));
        }
        return distance;
    };
    for(const auto& cell:window.cells) {
        const auto grid=*cell->cell.grid;
        const auto k=static_cast<std::size_t>((grid.y+1)*3+(grid.x+1));
        check(cell->cell.id==0x301+2*k&&cell->terrain&&cell->terrain->id==cell->cell.id+1&&cell->terrain->colors_rgb&&cell->terrain->normals_xyz,"M3 CELL/LAND identity and VNML/VCLR bytes");
        offsets[k]=frame.vertices.size();cells[k]=cell;
        append_terrain_mesh(*cell->terrain,grid,frame);
        for(const auto& ref:cell->references) {
            const auto base=ref.base;
            const std::string expected=base==location_probe_boulder?"meshes/test/boulder.nif":base==location_probe_conifer?"meshes/test/conifer.nif":"meshes/test/shrub.nif";
            const bool known=base>=location_probe_boulder&&base<=location_probe_shrub;
            resolved=resolved&&known&&ref.type==fourcc("REFR")&&ref.base_type==fourcc("STAT")&&!ref.unresolved_base
                &&ref.model_path==expected&&ref.child_group_type==9&&ref.cell==cell->cell.id&&ids.insert(ref.id).second;
            if(known)++counts[base-location_probe_boulder];
            const auto p=to_engine_position(ref.position_game_units);
            const auto h=index.sample_height(location_probe_world,p);
            grounded=grounded&&h&&near(*h,p.y);
            cell_coords=cell_coords&&grid_at(p)==grid;
            scale=scale&&ref.scale>=.65f&&ref.scale<=1.5f&&ref.rotation_radians.x==0&&ref.rotation_radians.y==0&&ref.rotation_radians.z>=0&&ref.rotation_radians.z<6.283186f;
            route_clear=route_clear&&distance_to_route(ref.position_game_units.x/128.f,ref.position_game_units.y/128.f)>3.25f;
        }
    }
    check(resolved&&ids.size()==184,"all 184 REFRs resolve unique and correct STAT/MODL paths");
    check(counts==std::array<unsigned,3>{33,93,58},"technical base instance counts");
    check(grounded&&cell_coords&&scale,"all REFR origins contact imported height in same cell; bounded scales/yaw");
    check(route_clear,"all reference origins clear approximately six-metre polyline corridor");
    check(frame.vertices.size()==9801&&frame.indices.size()==55296,"M3 terrain geometry exact counts");
    const auto edge_equal=[&](std::size_t a,std::size_t ai,std::size_t b,std::size_t bi) {
        const auto& av=frame.vertices[offsets[a]+ai];const auto& bv=frame.vertices[offsets[b]+bi];
        return cells[a]->terrain->heights_game_units[ai]==cells[b]->terrain->heights_game_units[bi]
            &&same(av.position,bv.position)&&same(av.normal,bv.normal)&&same(av.color,bv.color)&&av.uv==bv.uv;
    };
    bool seam=true;
    for(std::size_t y=0;y<3;++y)for(std::size_t x=0;x<3;++x) {
        const auto k=y*3+x;
        if(x<2)for(std::size_t i=0;i<land_side;++i)seam=seam&&edge_equal(k,i*land_side+land_side-1,k+1,i*land_side);
        if(y<2)for(std::size_t i=0;i<land_side;++i)seam=seam&&edge_equal(k,(land_side-1)*land_side+i,k+3,i);
    }
    check(seam,"M3 all twelve shared cell edges retain exact positions, heights, normals, VCLR and UVs");
    const auto spawn=to_engine_position(location_probe_spawn_game_units);
    const auto sh=index.sample_height(location_probe_world,spawn);
    check(sh&&near(*sh,472.f/70)&&grid_at(spawn)==CellGrid{0,-1},"M3 exact imported spawn height and grid");
    const auto spawncell=index.find_exterior(location_probe_world,{0,-1});
    const auto terrain=index.load_cell(spawncell->id)->terrain;
    constexpr auto color_idx=(16*land_side+11)*3;
    check(terrain&&terrain->colors_rgb&&(*terrain->colors_rgb)[color_idx]==223&&(*terrain->colors_rgb)[color_idx+1]==164&&(*terrain->colors_rgb)[color_idx+2]==108,"warm route VCLR preserved at spawn");

    bool walkable=true;std::optional<float> previous_height;Vec3 previous{};
    for(std::size_t k=1;k<waypoints.size();++k) {
        const auto a=waypoints[k-1],b=waypoints[k];
        for(int i=0;i<=32;++i) {
            const float t=static_cast<float>(i)/32;
            const Vec3 p=to_engine_position({128*(a[0]+t*(b[0]-a[0])),128*(a[1]+t*(b[1]-a[1])),0});
            const auto h=index.sample_height(location_probe_world,p);walkable=walkable&&h.has_value();
            if(previous_height&&h) {
                const float dist=std::hypot(p.x-previous.x,p.z-previous.z);
                if(dist>.001f)walkable=walkable&&std::abs(*h-*previous_height)/dist<.35f;
            }
            previous=p;previous_height=h;
        }
    }
    check(walkable,"decoded sampled route remains gentle crossing negative/positive CELL boundaries");
    Limits cap;cap.max_stream_references=12;
    auto limited=Index::build(data::Plugin::open(path),cap);
    const auto subset=limited.stream_window(location_probe_world,{0,0},1);
    check(subset.cells.size()==1&&subset.total_references==12&&subset.reference_budget_exhausted,"M3 stream reference budget enforced before reading extra cells");
}

void test_oblivion_probe(const fs::path& dir) {
    const auto path=write_oblivion_probe_fixture(dir);
    check(path.filename()=="sky_oblivion_probe.esm"&&write_oblivion_probe_fixture(dir)==path,"classic ESM deterministic repeat");
    auto plugin=data::Plugin::open(path);
    check(plugin.header().format==data::PluginFormat::Oblivion&&plugin.header().header_size()==20&&plugin.header().master()&&plugin.header().version==1.f,"classic HEDR1.0 and 20-byte framing");
    check(plugin.records().size()==208&&plugin.groups().size()==30&&plugin.header().declared_record_count==237&&plugin.header().next_object_id==0x844,"classic record/group count including LTEX");
    bool headers=true,layouts=true;
    for(std::size_t n=0;n<plugin.records().size();++n) {
        const auto& r=plugin.records()[n];headers=headers&&r.form_version==0&&r.unknown==0&&r.payload_offset-r.offset==20;
        if(r.type==fourcc("CELL")) {
            const auto payload=plugin.read_record(n);
            layouts=layouts&&payload.find(fourcc("DATA"))->size==1&&payload.find(fourcc("XCLC"))->size==8;
        }
    }
    check(headers&&layouts,"classic record offsets and one-byte CELL DATA / 8-byte XCLC");
    auto index=Index::build(plugin);
    check(index.stats().worlds==1&&index.stats().cells==9&&index.stats().land_records==9&&index.stats().reference_records==184,"classic world counts");
    const auto& w=index.worldspaces().at(oblivion_probe_world);
    check(w.world_flags==0&&!w.default_land_height_game_units&&!w.default_water_height_game_units&&w.climate==0&&w.water_type==0,"classic WRLD flags/IDs without fabricated TES5 defaults");
    auto old=Index::build(data::Plugin::open(write_location_probe_fixture(dir)));
    auto window=index.stream_window(oblivion_probe_world,{0,0},1);
    check(window.cells.size()==9&&window.total_references==184&&!window.reference_budget_exhausted,"classic nine streamed adjacent cells");
    bool same_land=true,same_refs=true,base_paths=true,vt=true;
    SceneFrame frame;
    std::array<unsigned,3> counts{};
    for(const auto& c:window.cells) {
        const auto g=*c->cell.grid;
        const auto prior=old.find_exterior(location_probe_world,g);
        const auto m3=old.load_cell(prior->id);
        const auto& land=*c->terrain;
        same_land=same_land&&c->cell.id==m3->cell.id+0x300&&land.id==m3->terrain->id+0x300
            &&land.heights_game_units==m3->terrain->heights_game_units&&land.normals_xyz==m3->terrain->normals_xyz&&land.colors_rgb==m3->terrain->colors_rgb;
        for(std::size_t q=0;q<4;++q) {
            const auto& b=land.base_textures[q];
            base_paths=base_paths&&b&&b->texture==oblivion_probe_land_texture&&b->quadrant==q&&b->layer_index==-1
                &&b->diffuse_path=="textures/landscape/technical/leafy_grass.dds";
        }
        vt=vt&&land.texture_ids==std::vector<FormId>{oblivion_probe_land_texture};
        same_refs=same_refs&&c->references.size()==m3->references.size();
        for(std::size_t r=0;r<c->references.size();++r) {
            const auto& ref=c->references[r];const auto& prev=m3->references.at(r);
            same_refs=same_refs&&ref.id==prev.id+0x300&&ref.base==prev.base+0x300&&ref.cell==prev.cell+0x300
                &&ref.model_path==prev.model_path&&same(ref.position_game_units,prev.position_game_units)
                &&same(ref.rotation_radians,prev.rotation_radians)&&ref.scale==prev.scale;
            ++counts.at(ref.base-oblivion_probe_boulder);
        }
        append_terrain_mesh(land,g,frame);
    }
    check(same_land&&same_refs&&counts==std::array<unsigned,3>{33,93,58},"classic geometry and REFR layout retains numeric M3 test data, different format/IDs");
    check(base_paths&&vt,"all 36 classic BTXT quadrant/LTEX ICON paths and VTEX IDs");
    check(frame.vertices.size()==9801&&frame.indices.size()==55296,"decoded classic LAND geometry counts");
    const auto central=index.load_cell(0x609);
    const auto& overlays=central->terrain->overlay_textures;
    check(overlays.size()==1&&overlays[0].texture==oblivion_probe_land_texture&&overlays[0].quadrant==0&&overlays[0].layer_index==0&&overlays[0].diffuse_path=="textures/landscape/technical/leafy_grass.dds","classic ATXT normalized metadata");
    check(overlays[0].alpha.size()==2&&overlays[0].alpha[0].vertex==0&&overlays[0].alpha[0].opacity==.25f&&overlays[0].alpha[1].vertex==288&&overlays[0].alpha[1].opacity==.75f,"classic VTXT alpha sample metadata");
    const auto ground=index.sample_height(oblivion_probe_world,to_engine_position(oblivion_probe_spawn_game_units));
    check(ground&&near(*ground,472.f/70),"classic decoded terrain spawn parity");
    Limits small;small.max_land_layers=3;
    auto capped=Index::build(plugin,small);
    rejects([&]{(void)capped.load_cell(0x609);},"classic LAND layer cap");
    small.max_land_layers=64;small.max_land_alpha_samples=1;
    auto alpha_cap=Index::build(plugin,small);
    rejects([&]{(void)alpha_cap.load_cell(0x609);},"classic LAND alpha cap");
    rejects([&]{(void)Index::build(load(write_location_probe_fixture(dir),path));},"mixed TES4/TES5 load order refused");

    // Classic dependent plugin with actual MAST indexing and LTEX override.
    auto patch=header("sky_oblivion_probe.esm",0,true);
    Bytes lt;sub(lt,fourcc("ICON"),str("AlternateTest.DDS"));
    cat(patch,group(fourcc("LTEX"),0,rec(fourcc("LTEX"),oblivion_probe_land_texture,lt,0,true),true));
    Bytes creature;sub(creature,fourcc("MODL"),str("test/creature.nif"));
    constexpr FormId actor_base=0x01000800,actor_ref=0x01000801;
    cat(patch,group(fourcc("CREA"),0,rec(fourcc("CREA"),actor_base,creature,0,true),true));
    Bytes ac,name,transform;u32(name,actor_base);sub(ac,fourcc("NAME"),name);
    for(int i=0;i<6;++i)f32(transform,0);
    sub(ac,fourcc("DATA"),transform);
    auto child=group(0x609,6,group(0x609,9,rec(fourcc("ACRE"),actor_ref,ac,0,true),true),true);
    Bytes wrld,climate,water;u32(climate,0x880);u32(water,0x881);
    sub(wrld,fourcc("CNAM"),climate);sub(wrld,fourcc("NAM2"),water);sub(wrld,fourcc("DATA"),Bytes{2});
    Bytes world_body=rec(fourcc("WRLD"),oblivion_probe_world,wrld,0,true);
    cat(world_body,group(oblivion_probe_world,1,child,true));cat(patch,group(fourcc("WRLD"),0,world_body,true));
    auto overridden=Index::build(load(path,write(dir/"classicpatch.esp",patch)));
    const auto new_cell=overridden.load_cell(0x609);
    check(new_cell->terrain->base_textures[0]->diffuse_path=="textures/landscape/alternatetest.dds","classic winning LTEX override path normalized through MAST");
    const auto actor=std::find_if(new_cell->references.begin(),new_cell->references.end(),[](const auto& r){return r.id==actor_ref;});
    check(actor!=new_cell->references.end()&&actor->type==fourcc("ACRE")&&actor->base==actor_base&&actor->base_type==fourcc("CREA")&&!actor->model_path,"classic ACRE indexed but not fabricated as static actor");
    const auto& ow=overridden.worldspaces().at(oblivion_probe_world);
    check(ow.climate==0x880&&ow.water_type==0x881&&ow.world_flags==2,"classic WRLD climate/water IDs and flags");
    Bytes bad=header("sky_oblivion_probe.esm",0,true),unsafe;
    sub(unsafe,fourcc("ICON"),str("..\\escape.dds"));
    cat(bad,group(fourcc("LTEX"),0,rec(fourcc("LTEX"),oblivion_probe_land_texture,unsafe,0,true),true));
    auto unsafe_index=Index::build(load(path,write(dir/"classicunsafe.esp",bad)));
    check(unsafe_index.load_cell(0x609)->terrain->base_textures[0]->texture==oblivion_probe_land_texture
          &&!unsafe_index.load_cell(0x609)->terrain->base_textures[0]->diffuse_path,"unsafe LTEX path refused without replacing height data");

    // A genuine classic CELL override cannot silently be treated as TES5.
    Bytes invalid=header("sky_oblivion_probe.esm",0,true),cell_payload,xy;
    sub(cell_payload,fourcc("DATA"),Bytes{0,0});u32(xy,0);u32(xy,0);u32(xy,0);sub(cell_payload,fourcc("XCLC"),xy);
    cat(invalid,group(fourcc("WRLD"),0,group(oblivion_probe_world,1,rec(fourcc("CELL"),0x609,cell_payload,0,true),true),true));
    rejects([&]{(void)Index::build(load(path,write(dir/"classicbadcell.esp",invalid)));},"classic CELL rejects nonclassic DATA layout");
}

void test_partial_oblivion_preview(const fs::path& dir) {
    const auto base=write_oblivion_probe_fixture(dir);
    Bytes patch=header("sky_oblivion_probe.esm",0,true);
    // Invented out-of-namespace values (not claims about the exact records in
    // the user's real master). Neither magic/script records nor bad world IDs
    // may be silently remapped into a live FormID.
    cat(patch,group(fourcc("MGEF"),0,rec(fourcc("MGEF"),0xff123456,{},0,true),true));
    cat(patch,group(fourcc("SCPT"),0,rec(fourcc("SCPT"),0x02123456,{},0,true),true));
    Bytes wrld,raw;u32(raw,0xffffffff);sub(wrld,fourcc("WNAM"),raw);sub(wrld,fourcc("CNAM"),raw);
    sub(wrld,fourcc("NAM2"),Bytes{0,0});sub(wrld,fourcc("DATA"),Bytes{0});
    Bytes worldbody=rec(fourcc("WRLD"),oblivion_probe_world,wrld,0,true);
    cat(worldbody,rec(fourcc("WRLD"),0x03000600,{},0,true));
    Bytes valid_cell,xy;u32(xy,0);u32(xy,0);sub(valid_cell,fourcc("DATA"),Bytes{0});sub(valid_cell,fourcc("XCLC"),xy);
    sub(valid_cell,fourcc("XCCM"),raw);sub(valid_cell,fourcc("XCWT"),Bytes{0,0});
    Bytes children=rec(fourcc("CELL"),0x609,valid_cell,0,true);
    cat(children,rec(fourcc("CELL"),0xff000609,valid_cell,0,true));
    Bytes data24;for(int n=0;n<6;++n)f32(data24,0);
    auto placed=[&](FormId id,FormId name,const Bytes& transform) {
        Bytes r,b;u32(b,name);sub(r,fourcc("NAME"),b);sub(r,fourcc("DATA"),transform);
        return rec(fourcc("REFR"),id,r,0,true);
    };
    Bytes refs=placed(0x01000811,0xfe000620,data24);
    cat(refs,placed(0x01000812,oblivion_probe_boulder,Bytes(12,0)));
    cat(refs,placed(0x01000813,oblivion_probe_boulder,data24));
    cat(refs,placed(0x01000814,0x01000820,data24));
    cat(refs,placed(0xff000815,oblivion_probe_boulder,data24));
    cat(children,group(0x609,6,group(0x609,9,refs,true),true));
    // A bad hierarchy and a bad LAND must not destroy the valid central cell.
    Bytes broken_land;sub(broken_land,fourcc("VHGT"),Bytes{0,0,0});
    cat(children,group(0x601,6,group(0x601,9,rec(fourcc("LAND"),0x602,broken_land,0,true),true),true));
    auto master=data::Plugin::open(base);
    const auto source=std::find_if(master.records().begin(),master.records().end(),[](const auto& r){return r.form_id==0x604;});
    Bytes text_land=master.read_record(static_cast<std::size_t>(source-master.records().begin())).bytes;
    Bytes badtex;u32(badtex,0xff000623);badtex.push_back(0);badtex.push_back(0);u16(badtex,0xffff);
    sub(text_land,fourcc("BTXT"),badtex);
    cat(children,group(0x603,6,group(0x603,9,rec(fourcc("LAND"),0x604,text_land,0,true),true),true));
    cat(worldbody,group(oblivion_probe_world,1,children,true));
    cat(worldbody,group(0xff000600,1,rec(fourcc("CELL"),0x01000810,valid_cell,0,true),true));
    cat(patch,group(fourcc("WRLD"),0,worldbody,true));
    Bytes duplicate_stat,model;
    sub(model,fourcc("MODL"),str("test/boulder.nif"));
    cat(duplicate_stat,rec(fourcc("STAT"),0x01000820,model,0,true));cat(duplicate_stat,rec(fourcc("STAT"),0x01000820,model,0,true));
    cat(duplicate_stat,rec(fourcc("STAT"),0x02000620,model,0,true));
    cat(patch,group(fourcc("STAT"),0,duplicate_stat,true));
    const auto path=write(dir/"partialclassic.esp",patch);
    bool strict_failed=false;
    try { (void)Index::build(load(base,path)); }
    catch(const std::exception& e) { const std::string message=e.what();strict_failed=message.find("MGEF")!=std::string::npos&&message.find("0xFF123456")!=std::string::npos; }
    check(strict_failed,"strict world rejects and contextualizes unmapped header ID");
    Limits lim;lim.allow_partial_preview=true;
    auto index=Index::build(load(base,path),lim);
    check(index.stats().skipped_unmapped_records==6&&index.stats().skipped_ambiguous_records==2,"preview counts invalid and conflicting records independently");
    check(index.stats().skipped_bad_world_records==1&&index.stats().unmapped_optional_fields==5,"preview counts bad hierarchy and optional fields");
    check(index.stats().cells==9&&index.stats().worlds==1&&!index.find_cell(0x01000810)&&!index.normalize_form_id(1,0xff000815),"preview preserves valid cells, no remapped invalid IDs");
    const auto central=index.load_cell(0x609);
    check(central->terrain&&central->references.size()==14&&index.stats().skipped_malformed_references==2,"preview skips individual bad refs retains LAND and valid references");
    const auto good=std::find_if(central->references.begin(),central->references.end(),[](const auto& r){return r.id==0x01000813;});
    const auto amb=std::find_if(central->references.begin(),central->references.end(),[](const auto& r){return r.id==0x01000814;});
    check(good!=central->references.end()&&good->model_path=="meshes/test/boulder.nif"&&amb!=central->references.end()&&amb->unresolved_base&&!amb->model_path,"preview resolves good base, no arbitrary winner for conflicting ID");
    check(!index.load_cell(0x601)->terrain&&index.stats().skipped_bad_world_records==2,"candidate-local malformed heightfield omitted not fabricated");
    auto tex=index.load_cell(0x603);
    check(tex->terrain&&!tex->terrain->base_textures[0]&&index.stats().skipped_texture_fields==1,"bad optional texture IDs do not erase decoded terrain");
    const auto& d=index.form_id_diagnostics();
    check(std::any_of(d.begin(),d.end(),[](const std::string& s){return s.find("0xFF123456")!=std::string::npos&&s.find("MGEF")!=std::string::npos;})
      &&std::any_of(d.begin(),d.end(),[](const std::string& s){return s.find("field=NAME")!=std::string::npos&&s.find("0xFE000620")!=std::string::npos;}),"bounded diagnostics show offending record/type/field/raw ID");
    lim.max_form_id_diagnostics=3;
    auto bounded=Index::build(load(base,path),lim);
    check(bounded.form_id_diagnostics().size()==3&&bounded.stats().skipped_unmapped_records==6,"preview diagnostic cap independent of total counts");
    lim.max_cells=1;
    rejects([&]{(void)Index::build(load(base,path),lim);},"preview never bypasses cell budget");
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
        test_terrain_probe(dir.path);
        test_location_probe(dir.path);
        test_oblivion_probe(dir.path);
        test_partial_oblivion_preview(dir.path);
        test_load_order(dir.path,base);
        std::cout << "world: " << checks << " checks passed (synthetic TES4/TES5 fixtures only)\n";
        return 0;
    } catch (const std::exception& e) {
        std::cerr << "world after " << checks << " checks: " << e.what() << '\n';
        return 1;
    }
}
