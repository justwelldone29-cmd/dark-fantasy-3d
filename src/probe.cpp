#include "sky/probe.hpp"
#include "sky/data.hpp"
#include "sky/data_fixture.hpp"
#include "sky/library.hpp"
#include "sky/import.hpp"
#include "sky/assets.hpp"
#include "sky/world.hpp"
#include "sky/runtime.hpp"
#include "sky/render.hpp"
#include "sky/technical_grass.hpp"
#include <memory>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <iomanip>
#include <sstream>
#include <stdexcept>
#include <string_view>
namespace sky::probe {
namespace fs=std::filesystem;
using data::Bytes;
void ensure(bool expr,const char* why){if(!expr)throw std::runtime_error(why);}
template<class F> void check(Report& out,const std::string& name,F f) {
 try{out.checks.push_back({name,true,f()});}
 catch(const std::exception& e){out.checks.push_back({name,false,e.what()});}
}
namespace {
std::string fold(std::string s){
 for(auto& c:s)if(c>='A'&&c<='Z')c=static_cast<char>(c-'A'+'a');
 return s;
}
fs::path make_run_dir(const fs::path& dir) {
 fs::create_directories(dir);
 auto ts=std::chrono::steady_clock::now().time_since_epoch().count();
 for(unsigned i=0;i<64;i++){
  auto p=dir/("synthetic-technical-"+std::to_string(ts)+"-"+std::to_string(i));
  if(fs::create_directory(p))return p;
 }
 throw std::runtime_error("could not create fixture directory");
}
void frame_camera(SceneFrame& f) {
 if(f.vertices.empty())return;
 Vec3 lo=f.vertices.front().position,hi=lo;
 for(auto& v:f.vertices) {
  lo.x=std::min(lo.x,v.position.x);lo.y=std::min(lo.y,v.position.y);lo.z=std::min(lo.z,v.position.z);
  hi.x=std::max(hi.x,v.position.x);hi.y=std::max(hi.y,v.position.y);hi.z=std::max(hi.z,v.position.z);
 }
 const float size=std::max({hi.x-lo.x,hi.y-lo.y,hi.z-lo.z,0.12f});
 f.camera.position={(lo.x+hi.x)/2,(lo.y+hi.y)/2+size*1.45f,(lo.z+hi.z)/2+size*2.7f};
 f.camera.yaw=0;f.camera.pitch=-std::atan2(1.45f,2.7f);f.camera.fov_degrees=65;
 f.clear={.025f,.032f,.048f,1};
}
}
bool Report::ok()const noexcept{return !checks.empty()&&std::all_of(checks.begin(),checks.end(),[](auto& c){return c.ok;});}
std::string Report::summary()const {
 std::ostringstream s;std::size_t n=0;
 for(auto& c:checks){s<<(c.ok?"PASS ":"FAIL ")<<c.name<<": "<<c.detail<<"\n";n+=c.ok;}
 s<<n<<"/"<<checks.size()<<" checks passed. Technical interoperability only; Skyrim/Oblivion gameplay not tested.";
 return s.str();
}
Report run_technical_probe(const fs::path& writable_directory) {
 Report out;
 fs::path dir;
 check(out,"Fixture setup",[&]{
  dir=make_run_dir(writable_directory);
  using namespace data::fixtures;
  write_test_file(dir/"Technical.esm",make_test_plugin());
  write_test_file(dir/"Technical104.bsa",make_test_bsa(104));
  write_test_file(dir/"Technical105.bsa",make_test_bsa(105));
  return std::string("original minimal TES4/BSA test bytes created");
 });
 if(dir.empty())return out;
 check(out,"TES4 ESM/ESP framing",[&]{
  auto p=data::Plugin::open(dir/"Technical.esm");
  ensure(p.records().size()==2&&p.groups().size()==1,"unexpected record/group count");
  auto fields=p.read_record(1);const auto* edid=fields.find(data::fourcc("EDID"));ensure(edid!=nullptr,"missing EDID");
  auto bytes=fields.view(*edid);
  ensure(bytes.size()>1&&bytes.back()==0,"invalid EDID");
  std::string name(reinterpret_cast<const char*>(bytes.data()),bytes.size()-1);
  ensure(name=="NativeProbeStatic","EDID mismatch");
  return std::string("2 records, 1 GRUP, verified EDID");
 });
 for(unsigned version:{104u,105u}){
  check(out,"BSA "+std::to_string(version),[&]{
   auto b=data::BsaArchive::open(dir/("Technical"+std::to_string(version)+".bsa"));
   ensure(b.header().version==version,"archive version mismatch");
   auto bytes=b.read("test/probe.txt");
   ensure(std::string(bytes.begin(),bytes.end())=="Native archive probe\n","archive extraction mismatch");
   return std::string("indexed one entry, exact payload extracted");
  });
 }
 // Actual NIF resource is read through the BSA provider; DDS is a separate technical fixture.
 check(out,"BSA -> NIF SSE -> render mesh",[&]{
  auto bytes=assets::make_test_nif();
  data::fixtures::write_test_file(dir/"TechnicalMesh.bsa",data::fixtures::make_test_archive({{"meshes/test/probe.nif",bytes},{"textures/technical_fixture.dds",assets::make_technical_texture_dds()}},104));
  auto lib=library::DataLibrary::open(dir);
  ensure(lib.issues().empty(),"unexpected catalog issue");
  auto loaded=lib.read("meshes/test/probe.nif");
  ensure(loaded==bytes,"archive resource bytes mismatch");
  auto doc=assets::parse_nif(loaded);
  ensure(!doc.meshes.empty(),"NIF contains no supported imported mesh");
  for(auto& mesh:doc.meshes)assets::append_nif_mesh(mesh,out.frame,1.f);
  ensure(!out.frame.vertices.empty()&&!out.frame.indices.empty(),"decoded frame empty");
  frame_camera(out.frame);
  std::string why;if(!render::validate_scene(out.frame,&why))throw std::runtime_error(why);
  return std::to_string(out.frame.vertices.size())+" imported vertices, "+std::to_string(out.frame.indices.size())+" indices; technical view scale";
 });
 check(out,"NIF LE header/mesh",[&]{
  auto bytes=assets::make_test_nif(false);
  auto doc=assets::parse_nif(bytes);
  ensure(doc.header.bs_version==83,"legacy stream version mismatch");
  ensure(!doc.meshes.empty(),"legacy fixture mesh not decoded");
  return std::string("Skyrim LE BS83 technical mesh decoded");
 });
 check(out,"DDS BC1 decode",[&]{
  auto bytes=assets::make_test_dds();auto meta=assets::parse_dds(bytes);auto rgba=assets::decode_dds_rgba8(bytes,meta);
  ensure(meta.width==4&&meta.height==4&&rgba.size()==64,"DDS metadata/decode size mismatch");
  return std::string("4x4 compressed image -> 64 RGBA bytes");
 });
 check(out,"WRLD/CELL/LAND/REFR streaming",[&]{
  const auto file=world::write_probe_fixture(dir);
  auto idx=world::Index::build(data::Plugin::open(file));
  ensure(!idx.worldspaces().empty()&&!idx.cells().empty(),"missing imported world/cell");
  auto cell=idx.load_cell(0x101);
  ensure(cell&&cell->terrain&&cell->cell.grid,"missing decoded LAND");
  SceneFrame terrain;world::append_terrain_mesh(*cell->terrain,*cell->cell.grid,terrain);
  ensure(terrain.vertices.size()==1089&&terrain.indices.size()==6144,"wrong technical LAND mesh");
  auto stream=idx.stream_window(0x100,{0,0},0);ensure(stream.cells.size()==1,"stream mismatch");
  ensure(!cell->references.empty(),"missing placed technical reference");
  auto ref=std::find_if(cell->references.begin(),cell->references.end(),[](auto& r){return r.model_path&&*r.model_path=="meshes/test/probe.nif";});
  ensure(ref!=cell->references.end(),"missing expected STAT/MODL link");
  auto lib=library::DataLibrary::open(dir);
  const auto nif=lib.read(*ref->model_path);
  const auto imported=assets::parse_nif(nif);
  ensure(!imported.meshes.empty(),"placed NIF did not decode");
  SceneFrame placed;
  assets::append_nif_mesh(imported.meshes.front(),placed,idx.limits().game_units_per_meter);
  const auto first=placed.vertices.front().position;
  world::transform_imported_vertices(placed.vertices,*ref,idx.limits().game_units_per_meter);
  const auto expected=world::to_engine_position(ref->position_game_units,idx.limits().game_units_per_meter);
  const auto actual=placed.vertices.front().position;
  ensure(std::fabs(actual.x-first.x-expected.x)<.001f&&std::fabs(actual.y-first.y-expected.y)<.001f&&std::fabs(actual.z-first.z-expected.z)<.001f,"reference coordinate/placement mismatch");
  importer::Request request;request.ordered_plugins={file.filename().string()};request.normalized_cell=0x101;
  auto full=importer::import_cell(lib,request);
  ensure(full.refs_loaded==1&&full.static_meshes>0&&full.terrain_vertices==1089,"integrated cell import mismatch");
  ensure(full.frame.textures.size()==1,"DDS texture path from imported NIF failed");
  return "indexed "+std::to_string(idx.stats().cells)+" cells; decoded LAND 33x33 and placed BSA NIF + decoded diffuse DDS from actual REFR/STAT path";
 });
 check(out,"Papyrus/animation/physics subset",[&]{
  std::string detail;bool ok=runtime::technical_self_test(&detail);ensure(ok,detail.c_str());return detail;
 });
 return out;
}
Report run_terrain_probe(const fs::path& writable_directory) {
 Report out;
 fs::path dir,plugin_file;
 std::shared_ptr<world::Index> index;
 check(out,"M2 technical fixture",[&]{
  dir=make_run_dir(writable_directory);
  plugin_file=world::write_terrain_probe_fixture(dir);
  const auto texture=Bytes(fixture::leafy_grass_dds.begin(),fixture::leafy_grass_dds.end());
  auto archive=data::fixtures::make_test_archive({{"textures/technical/leafy_grass.dds",texture},{"meshes/technical/probe.nif",assets::make_test_nif()}},105);
  data::fixtures::write_test_file(dir/"TechnicalTerrain.bsa",archive);
  return std::string("synthetic 3x3 TES5 WRLD/CELL/LAND plugin and CC0 photo texture packed into BSA105");
 });
 if(dir.empty()||plugin_file.empty())return out;
 check(out,"M2 streamed CELL/LAND",[&]{
  index=std::make_shared<world::Index>(world::Index::build(data::Plugin::open(plugin_file)));
  ensure(index->stats().exterior_cells==9,"expected 9 indexed exterior cells");
  auto stream=index->stream_window(world::terrain_probe_world,{0,0},1);
  ensure(stream.cells.size()==9,"expected 9 streamed cells");
  for(auto& c:stream.cells){
   ensure(c->terrain&&c->cell.grid,"missing decoded LAND in connected fixture");
   world::append_terrain_mesh(*c->terrain,*c->cell.grid,out.frame,index->limits().game_units_per_meter);
  }
  ensure(out.frame.vertices.size()==9801&&out.frame.indices.size()==55296,"incorrect terrain vertex/index count");
  out.terrain_height=[index](Vec3 pos){return index->sample_height(world::terrain_probe_world,pos);};
  ensure(out.terrain_height({29.26f,0,-29.26f}).has_value(),"central LAND height not available");
  return "9 streamed cells, "+std::to_string(out.frame.vertices.size())+" decoded terrain vertices / "+std::to_string(out.frame.indices.size()/3)+" triangles; terrain sampling live";
 });
 check(out,"M2 BSA105 -> DDS BC1 -> RGBA8",[&]{
  auto lib=library::DataLibrary::open(dir);
  ensure(lib.issues().empty(),"unexpected BSA/catalog issue");
  const auto bytes=lib.read("textures/technical/leafy_grass.dds");
  ensure(bytes.size()==fixture::leafy_grass_dds.size()&&std::equal(bytes.begin(),bytes.end(),fixture::leafy_grass_dds.begin()),"archive DDS bytes mismatch");
  auto meta=assets::parse_dds(bytes);auto rgba=assets::decode_dds_rgba8(bytes,meta);
  ensure(meta.width==512&&meta.height==512&&rgba.size()==512u*512u*4u,"wrong DDS dimensions");
  // Legacy BC1 lacks sRGB metadata; known CC0 diffuse photography is sRGB.
  out.frame.textures.push_back({meta.width,meta.height,std::move(rgba),true});
  ensure(!out.frame.indices.empty(),"terrain unavailable");
  out.frame.batches.clear();
  out.frame.batches.push_back({0,static_cast<std::uint32_t>(out.frame.indices.size()),0});
  return std::string("512x512 BC1 CC0 Leafy Grass photoscan extracted and decoded, UV tile ~2m");
 });
 check(out,"M2 render geometry and camera",[&]{
  ensure(!out.frame.textures.empty()&&!out.frame.batches.empty(),"missing terrain texture");
  out.frame.terrain_lighting=true;
  out.frame.clear={.48f,.65f,.82f,1.f};
  const Vec3 camera{45.f,34.f,37.f}, target{29.26f,9.f,-40.f};
  const float dx=target.x-camera.x,dy=target.y-camera.y,dz=target.z-camera.z;
  out.frame.camera.position=camera;
  out.frame.camera.yaw=std::atan2(dx,-dz);
  out.frame.camera.pitch=std::atan2(dy,std::sqrt(dx*dx+dz*dz));
  out.frame.camera.fov_degrees=65;
  std::string why;if(!render::validate_scene(out.frame,&why))throw std::runtime_error(why);
  return std::string("validated texture batch, UVs, normals, terrain lighting and camera");
 });
 return out;
}
Report probe_directory(const fs::path& folder){
 Report out;
 check(out,"Selected local Data directory",[&]{
  auto lib=library::DataLibrary::open(folder);
  for(auto& p:lib.plugins())out.checks.push_back({"Plugin "+p.path().filename().string(),true,std::to_string(p.records().size())+" indexed records / "+std::to_string(p.groups().size())+" groups"});
  for(auto& b:lib.archives())out.checks.push_back({"Archive "+b.path().filename().string(),true,std::to_string(b.entries().size())+" indexed entries, BSA "+std::to_string(b.header().version)});
  for(auto& i:lib.issues())out.checks.push_back({i.filename,false,i.detail});
  ensure(!lib.plugins().empty(),"no supported ESM/ESP/ESL found");
  const auto it=std::find_if(lib.plugins().begin(),lib.plugins().end(),[](auto& p){const auto name=fold(p.path().filename().string());return name=="skyrim.esm"||name=="oblivion.esm";});
  ensure(it!=lib.plugins().end(),"Skyrim.esm or Oblivion.esm was not found or could not be indexed");
  return "read-only catalog: "+std::to_string(lib.plugins().size())+" plugins, "+std::to_string(lib.archives().size())+" archives; actual load order and engine integration pending";
 });
 return out;
}
static Report run_location(const fs::path& writable_directory,bool oblivion){
 const auto active_world=oblivion?world::oblivion_probe_world:world::location_probe_world;
 Report out;fs::path dir,plugin_file;
 std::shared_ptr<world::Index> index;
 check(out,oblivion?"M4 TES4 original-format location fixture":"M3 original-format location fixture",[&]{
  dir=make_run_dir(writable_directory);
  plugin_file=oblivion?world::write_oblivion_probe_fixture(dir):world::write_location_probe_fixture(dir);
  using assets::TechnicalMesh;
  const auto texture=Bytes(fixture::leafy_grass_dds.begin(),fixture::leafy_grass_dds.end());
  auto archive=data::fixtures::make_test_archive({
    {"textures/technical/leafy_grass.dds",texture},
    {"textures/landscape/technical/leafy_grass.dds",texture},
    {"meshes/test/boulder.nif",assets::make_technical_mesh_nif(TechnicalMesh::boulder)},
    {"meshes/test/conifer.nif",assets::make_technical_mesh_nif(TechnicalMesh::conifer)},
    {"meshes/test/shrub.nif",assets::make_technical_mesh_nif(TechnicalMesh::shrub)}},oblivion?103:105);
  data::fixtures::write_test_file(dir/"TechnicalLocation.bsa",archive);
  return std::string(oblivion?"generated TES4 world and BSA103 with legacy synthetic NIF meshes and CC0 diffuse DDS":"generated TES5 world and BSA105 with 3 synthetic NIF meshes and CC0 diffuse DDS");
 });
 if(plugin_file.empty())return out;
 check(out,oblivion?"M4 TES4 CELL/LAND/REFR/STAT -> BSA103/NIF/DDS scene":"M3 CELL/LAND/REFR/STAT -> BSA/NIF/DDS scene",[&]{
  auto lib=library::DataLibrary::open(dir);ensure(lib.issues().empty(),"fixture data catalog issue");
  index=std::make_shared<world::Index>(world::Index::build(data::Plugin::open(plugin_file)));
  auto stream=index->stream_window(active_world,{0,0},1);
  ensure(stream.cells.size()==9,"expected 9 technical exterior cells");
  auto dds=lib.read("textures/technical/leafy_grass.dds");
  auto info=assets::parse_dds(dds);
  out.frame.textures.push_back({info.width,info.height,assets::decode_dds_rgba8(dds,info),true});
  std::size_t refs=0,loaded=0,land=0,meshes=0;
  for(const auto& cell:stream.cells){
   importer::Request req;req.normalized_cell=cell->cell.id;
   auto imported=importer::import_indexed_cell(lib,*index,req);
   ensure(imported.terrain_vertices==1089,"missing cell LAND");
   const auto& src=imported.frame;
   for(const auto& t:src.textures)ensure(t.rgba8==out.frame.textures.front().rgba8,"unexpected technical texture");
   ensure(out.frame.vertices.size()+src.vertices.size()<=render::kMaxVertices&&out.frame.indices.size()+src.indices.size()<=render::kMaxIndices,"location geometry exceeds budget");
   const auto base_vertex=static_cast<std::uint32_t>(out.frame.vertices.size());
   const auto base_index=static_cast<std::uint32_t>(out.frame.indices.size());
   out.frame.vertices.insert(out.frame.vertices.end(),src.vertices.begin(),src.vertices.end());
   for(auto i:src.indices)out.frame.indices.push_back(base_vertex+i);
   for(const auto& b:src.batches){
    const std::int32_t texture=(b.texture_index>=0||(b.first_index==0&&b.index_count==6144))?0:-1;
    out.frame.batches.push_back({base_index+b.first_index,b.index_count,texture});
   }
   refs+=imported.refs_total;loaded+=imported.refs_loaded;land+=imported.terrain_vertices;meshes+=imported.static_meshes;
  }
  ensure(land==9801&&refs>0&&loaded==refs&&meshes>=refs,"location did not import all technical references");
  out.terrain_height=[index,active_world](Vec3 pos){return index->sample_height(active_world,pos);};
  if(oblivion)ensure(!out.frame.textures.empty(),"legacy LAND texture not decoded");
  return "9 connected LAND cells, "+std::to_string(loaded)+"/"+std::to_string(refs)+" placed references; "+std::to_string(out.frame.vertices.size())+" vertices, "+std::to_string(out.frame.indices.size()/3)+" triangles";
 });
 check(out,oblivion?"M4 TES4 terrain sample / spawn and Vulkan frame":"M3 terrain sample / spawn and Vulkan frame",[&]{
  ensure(static_cast<bool>(out.terrain_height),"location terrain unavailable");
  Vec3 spawn=world::to_engine_position(oblivion?world::oblivion_probe_spawn_game_units:world::location_probe_spawn_game_units);
  auto y=out.terrain_height(spawn);ensure(y.has_value(),"missing spawn ground");spawn.y=*y;
  out.spawn_feet=spawn;out.spawn_yaw=oblivion?world::oblivion_probe_spawn_yaw:world::location_probe_spawn_yaw;
  out.frame.camera.position={spawn.x,spawn.y+3.f,spawn.z+5.5f};
  out.frame.camera.pitch=-.22f;out.frame.camera.yaw=0.f;out.frame.camera.fov_degrees=65;
  out.frame.terrain_lighting=true;out.frame.clear={.48f,.65f,.82f,1.f};
  std::string why;if(!render::validate_scene(out.frame,&why))throw std::runtime_error(why);
  return std::string("live LAND height callback, valid third-person starting point, indexed render batches");
 });
 return out;
}
Report run_location_probe(const fs::path& p){return run_location(p,false);}
Report run_oblivion_location_probe(const fs::path& p){return run_location(p,true);}
Report run_imported_cell_probe(const fs::path& folder,const std::function<void(std::string_view)>& progress){
 Report out;
 std::optional<library::DataLibrary> lib;
 check(out,"Imported Data / read-only catalog",[&]{
  if(progress)progress("Indexing ESM/ESP files and BSA directory metadata");
  library::Limits limits;limits.max_asset_bytes=32ull*1024*1024;limits.per_file.max_entry_bytes=32u*1024*1024;limits.max_total_metadata_bytes=256ull*1024*1024;
  lib.emplace(library::DataLibrary::open(folder,limits));
  return std::to_string(lib->plugins().size())+" plugins / "+std::to_string(lib->archives().size())+" BSA archives indexed; "+std::to_string(lib->issues().size())+" catalog issues; "+std::to_string(lib->metadata_bytes()/(1024*1024))+" MiB retained index estimate; "+std::to_string(lib->deferred().size())+" deferred entries";
 });
 if(!lib)return out;
 for(const auto& issue:lib->issues()) {
  if(out.checks.size()>=17)break;
  out.checks.push_back({issue.filename,false,issue.detail});
 }
 check(out,"Actual game master exterior preview",[&]{
  auto selected=importer::preview_game_master(*lib,progress);
  if(progress)progress("Validating imported render frame");
  ensure(!selected.imported.frame.vertices.empty(),"no supported geometry");
  std::string why;if(!render::validate_scene(selected.imported.frame,&why))throw std::runtime_error(why);
  auto& r=selected.imported;
  auto count=r.frame.vertices.size();out.frame=std::move(r.frame);
  std::ostringstream s;s<<selected.master_name<<" CELL 0x"<<std::hex<<selected.cell<<std::dec<<" ("<<selected.world_name<<"): "<<count<<" vertices, "<<r.terrain_vertices<<" LAND vertices, "<<r.refs_loaded<<"/"<<r.refs_total<<" references, "<<r.static_meshes<<" supported NIF meshes; "<<r.diagnostics.size()<<" resource diagnostics. Base master only; no full game launch.";
  for(std::size_t n=0;n<std::min<std::size_t>(r.diagnostics.size(),6);++n)s<<"\nUnsupported: "<<r.diagnostics[n];
  return s.str();
 });
 return out;
}
} // namespace sky::probe
