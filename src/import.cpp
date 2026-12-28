#include "sky/import.hpp"
#include "sky/assets.hpp"
#include <algorithm>
#include <cmath>
#include <limits>
#include <stdexcept>
#include <unordered_set>
#include <unordered_map>
#include <tuple>
namespace sky::importer {
namespace {
std::string fold(std::string s){
 for(auto& c:s)if(c>='A'&&c<='Z')c=static_cast<char>(c-'A'+'a');
 return s;
}
void merge(SceneFrame& dst,const SceneFrame& src,const Request& req,std::int32_t texture_index=-1){
 if(dst.vertices.size()>req.max_vertices||src.vertices.size()>req.max_vertices-dst.vertices.size()||
    dst.indices.size()>req.max_indices||src.indices.size()>req.max_indices-dst.indices.size())throw std::runtime_error("merged mesh budget exceeded");
 if(dst.vertices.size()+src.vertices.size()>std::numeric_limits<std::uint32_t>::max())throw std::runtime_error("index overflow");
 auto offset=static_cast<std::uint32_t>(dst.vertices.size());
 const auto first=static_cast<std::uint32_t>(dst.indices.size());
 if(first&&dst.batches.empty())dst.batches.push_back({0,first,-1});
 for(auto i:src.indices)if(i>=src.vertices.size())throw std::runtime_error("source mesh index out of bounds");
 dst.vertices.insert(dst.vertices.end(),src.vertices.begin(),src.vertices.end());
 dst.indices.reserve(dst.indices.size()+src.indices.size());
 for(auto i:src.indices)dst.indices.push_back(offset+i);
 if(!src.indices.empty())dst.batches.push_back({first,static_cast<std::uint32_t>(src.indices.size()),texture_index});
}
void frame_bounds(SceneFrame& frame){
 if(frame.vertices.empty())return;
 Vec3 lo=frame.vertices.front().position,hi=lo;
 for(auto& v:frame.vertices){
  lo.x=std::min(lo.x,v.position.x);lo.y=std::min(lo.y,v.position.y);lo.z=std::min(lo.z,v.position.z);
  hi.x=std::max(hi.x,v.position.x);hi.y=std::max(hi.y,v.position.y);hi.z=std::max(hi.z,v.position.z);
 }
 float size=std::max({hi.x-lo.x,hi.y-lo.y,hi.z-lo.z,0.12f});
 frame.camera.position={(lo.x+hi.x)/2,(lo.y+hi.y)/2+size*.7f,(lo.z+hi.z)/2+size*1.6f};
 frame.camera.yaw=0;frame.camera.pitch=-0.38f;frame.camera.fov_degrees=65;
}
}
Result import_cell(const library::DataLibrary& library,const Request& req){
 if(req.ordered_plugins.empty()||!req.normalized_cell)throw std::invalid_argument("explicit plugin order and cell FormID are required");
 if(req.max_vertices==0||req.max_vertices>2'000'000||req.max_indices==0||req.max_indices>6'000'000||req.max_refs>100'000||req.max_meshes>100'000)throw std::invalid_argument("invalid import budget");
 std::unordered_set<std::string> seen;
 std::vector<data::Plugin> plugins;
 for(auto& raw:req.ordered_plugins) {
  if(raw.empty()||raw.find_first_of("/\\:")!=std::string::npos||raw=="."||raw=="..")throw std::invalid_argument("plugin must be a top-level filename");
  auto name=fold(raw);if(!seen.insert(name).second)throw std::invalid_argument("duplicate plugin in order");
  const auto match=std::find_if(library.plugins().begin(),library.plugins().end(),[&](const auto& p){return fold(p.path().filename().string())==name;});
  if(match==library.plugins().end())throw std::runtime_error("plugin not indexed: "+raw);
  const auto duplicates=std::count_if(library.plugins().begin(),library.plugins().end(),[&](const auto& p){return fold(p.path().filename().string())==name;});
  if(duplicates!=1)throw std::runtime_error("ambiguous plugin filename: "+raw);
  plugins.push_back(*match);
 }
 auto index=world::Index::build(std::move(plugins));
 return import_indexed_cell(library,index,req);
}
Result import_indexed_cell(const library::DataLibrary& library,world::Index& index,const Request& req){
 if(!req.normalized_cell||!req.max_vertices||req.max_vertices>2'000'000||!req.max_indices||req.max_indices>6'000'000||req.max_refs>100'000||req.max_meshes>100'000||!req.max_texture_bytes||req.max_texture_bytes>64u*1024u*1024u||!req.max_texture_dimension||req.max_texture_dimension>4096)throw std::invalid_argument("invalid indexed import request");
 auto cell=index.load_cell(req.normalized_cell);if(!cell)throw std::runtime_error("cell missing or marked deleted");
 Result out;out.refs_total=cell->references.size();
 std::unordered_map<std::string,std::int32_t> texture_cache;
 std::size_t texture_bytes=0;
 auto load_diffuse=[&](const std::string& path)->std::int32_t {
  if(auto found=texture_cache.find(path);found!=texture_cache.end())return found->second;
  try {
   if(out.frame.textures.size()>=64)throw std::runtime_error("texture count budget");
   auto bytes=library.read(path);assets::Limits limits;limits.max_texture_dimension=req.max_texture_dimension;limits.max_decoded_bytes=req.max_texture_bytes;
   auto info=assets::parse_dds(bytes,limits);auto rgba=assets::decode_dds_rgba8(bytes,info,0,limits);
   if(rgba.size()>req.max_texture_bytes-texture_bytes)throw std::runtime_error("texture byte budget");
   auto index=static_cast<std::int32_t>(out.frame.textures.size());texture_bytes+=rgba.size();
   // Legacy diffuse DDS has no sRGB flag; the Skyrim diffuse slot is handled as color, not data.
   out.frame.textures.push_back({info.width,info.height,std::move(rgba),true});
   texture_cache.emplace(path,index);return index;
  }catch(const std::exception& e){if(out.diagnostics.size()<512)out.diagnostics.push_back(path+": "+e.what());texture_cache.emplace(path,-1);return -1;}
 };
 auto diffuse=[&](const assets::NifMesh& mesh)->std::int32_t {if(!mesh.has_uv)return -1;auto path=assets::normalised_diffuse_texture_path(mesh);return path?load_diffuse(*path):-1;};
 if(req.include_land&&cell->terrain&&cell->cell.grid){
  try{
   SceneFrame land;world::append_terrain_mesh(*cell->terrain,*cell->cell.grid,land,index.limits().game_units_per_meter,req.max_vertices);
   // TES4 BTXT quadrants: bottom-left, bottom-right, top-left, top-right.
   // LAND geometry is emitted row-major as six indices per quad. Use actual
   // resolved LTEX ICON DDS per quadrant; overlays/texture scale are still partial.
   std::array<std::int32_t,4> bases{-1,-1,-1,-1};bool any_base=false;
   for(std::size_t q=0;q<4;++q){const auto& layer=cell->terrain->base_textures[q];if(layer&&layer->diffuse_path){any_base=true;bases[q]=load_diffuse(*layer->diffuse_path);}}
   // Classic Oblivion diagnostic estimate: 12 texture repeats per cell, as documented by OpenMW ESM4 LAND reader.
   if(any_base)for(auto& v:land.vertices)for(auto& uv:v.uv)uv*=world::terrain_probe_texture_repeat_game_units/(world::cell_game_units/12.f);
   if(!cell->terrain->overlay_textures.empty())out.diagnostics.push_back("LAND: original overlay texture blending is not implemented");
   merge(out.frame,land,req,bases[0]);out.terrain_vertices=land.vertices.size();
   if(any_base&&!std::all_of(bases.begin(),bases.end(),[&](auto b){return b==bases[0];})){
    const auto first=out.frame.batches.back().first_index;out.frame.batches.pop_back();
    for(std::uint32_t row=0;row<32;++row)for(std::uint32_t half=0;half<2;++half){
     const auto q=(row>=16?2u:0u)+half;
     const MeshBatch b{first+(row*32u+half*16u)*6u,96u,bases[q]};
     if(!out.frame.batches.empty()&&out.frame.batches.back().texture_index==b.texture_index&&out.frame.batches.back().first_index+out.frame.batches.back().index_count==b.first_index)out.frame.batches.back().index_count+=b.index_count;
     else out.frame.batches.push_back(b);
    }
   }
  }
  catch(const std::exception& e){out.diagnostics.push_back(std::string("LAND: ")+e.what());}
 }
 for(std::size_t r=0;r<cell->references.size();r++){
  const auto& ref=cell->references[r];
  if(r>=req.max_refs||out.static_meshes>=req.max_meshes){out.refs_skipped+=cell->references.size()-r;out.diagnostics.push_back("reference/mesh budget exhausted");break;}
  if(ref.initially_disabled()||ref.unresolved_base||!ref.model_path){++out.refs_skipped;continue;}
  bool loaded=false;
  try {
   auto bytes=library.read(*ref.model_path);
   assets::Limits l;l.max_vertices=req.max_vertices;l.max_indices=req.max_indices;
   auto doc=assets::parse_nif(bytes,l);
   if(doc.meshes.empty())throw std::runtime_error("no supported static geometry");
   for(auto& n:doc.meshes){
    if(out.static_meshes>=req.max_meshes)break;
    try {
     SceneFrame placed;assets::append_nif_mesh(n,placed,index.limits().game_units_per_meter);
     world::transform_imported_vertices(placed.vertices,ref,index.limits().game_units_per_meter);
     merge(out.frame,placed,req,diffuse(n));++out.static_meshes;loaded=true;
    } catch(const std::exception& e){if(out.diagnostics.size()<512)out.diagnostics.push_back(*ref.model_path+": "+e.what());}
   }
   if(!loaded&&out.diagnostics.size()<512)out.diagnostics.push_back(*ref.model_path+": no supported static mesh appended");
  } catch(const std::exception& e){if(out.diagnostics.size()<512)out.diagnostics.push_back(*ref.model_path+": "+e.what());}
  if(loaded)++out.refs_loaded;else ++out.refs_skipped;
 }
 out.frame.terrain_lighting=true;frame_bounds(out.frame);
 return out;
}
static PreviewResult preview_master(const library::DataLibrary& lib, std::string expected,const std::function<void(std::string_view)>& progress={}){
 const data::Plugin* master=nullptr;
 for(const auto& p:lib.plugins())if(fold(p.path().filename().string())==expected){
  if(master)throw std::runtime_error("ambiguous "+expected);
  master=&p;
 }
 if(!master)throw std::runtime_error(expected+" not indexed");
 if(progress)progress("Indexing master world/cell records");
 world::Limits preview_limits;preview_limits.allow_partial_preview=true;
 preview_limits.max_cached_cells=2;preview_limits.max_cached_references=4096;
 auto index=world::Index::build(*master,preview_limits);
 // Prefer Tamriel when present, then cells near each world origin, stable by IDs.
 std::vector<const world::Cell*> candidates;
 for(auto& [id,c]:index.cells())if(c.kind==world::CellKind::exterior&&c.grid)candidates.push_back(&c);
 auto rank=[&](const world::Cell* c){
  const auto w=index.worldspaces().find(c->worldspace);
  const bool tamriel=w!=index.worldspaces().end()&&fold(w->second.editor_id)=="tamriel";
  const auto x=static_cast<std::int64_t>(c->grid->x),y=static_cast<std::int64_t>(c->grid->y);
  return std::tuple{!tamriel,std::abs(x)+std::abs(y),c->worldspace,c->id};
 };
 std::sort(candidates.begin(),candidates.end(),[&](auto a,auto b){return rank(a)<rank(b);});
 std::string last_error;
 if(progress)progress("Decoding a supported exterior LAND and static objects");
 for(std::size_t n=0;n<std::min<std::size_t>(candidates.size(),64);++n){
  const auto c=candidates[n];
  try {
   auto loaded=index.load_cell(c->id);if(!loaded||!loaded->terrain)continue;
   Request req;req.normalized_cell=c->id;req.max_refs=128;req.max_meshes=128;req.max_vertices=180000;req.max_indices=540000;req.max_texture_dimension=2048;req.max_texture_bytes=24u*1024u*1024u;
   auto imported=import_indexed_cell(lib,index,req);
   if(!imported.terrain_vertices)continue;
   const auto& stats=index.stats();
   if(stats.skipped_unmapped_records||stats.skipped_ambiguous_records||stats.skipped_bad_world_records||stats.unmapped_optional_fields||stats.skipped_malformed_references||stats.skipped_texture_fields){
    imported.diagnostics.insert(imported.diagnostics.begin(),"Partial world index: "+std::to_string(stats.skipped_unmapped_records)+" unmapped IDs, "+std::to_string(stats.skipped_ambiguous_records)+" ambiguous records, "+std::to_string(stats.skipped_bad_world_records)+" invalid world/cell entries, "+std::to_string(stats.unmapped_optional_fields)+" optional unresolved IDs, "+std::to_string(stats.skipped_malformed_references)+" malformed references, "+std::to_string(stats.skipped_texture_fields)+" texture fields skipped; no IDs remapped.");
    const auto& details=index.form_id_diagnostics();
    const auto n=std::min<std::size_t>(details.size(),5);
    imported.diagnostics.insert(imported.diagnostics.begin()+1,details.begin(),details.begin()+n);
   }
   auto w=index.worldspaces().find(c->worldspace);
   return {std::move(imported),c->id,w==index.worldspaces().end()?std::string{}:w->second.editor_id,master->path().filename().string()};
  }catch(const std::exception& e){last_error=e.what();}
 }
 std::string note="no readable exterior LAND in first 64 master cells ("+std::to_string(candidates.size())+" candidates): "+last_error;
 for(std::size_t n=0;n<std::min<std::size_t>(index.form_id_diagnostics().size(),5);++n)note+="\n"+index.form_id_diagnostics()[n];
 throw std::runtime_error(note);
}
PreviewResult preview_skyrim_master(const library::DataLibrary& lib){return preview_master(lib,"skyrim.esm");}
PreviewResult preview_game_master(const library::DataLibrary& lib,const std::function<void(std::string_view)>& progress){
 bool skyrim=false,oblivion=false;
 for(const auto& p:lib.plugins()){
  const auto name=fold(p.path().filename().string());
  skyrim|=name=="skyrim.esm";oblivion|=name=="oblivion.esm";
 }
 if(skyrim&&oblivion)throw std::runtime_error("Both Skyrim.esm and Oblivion.esm present; choose a separate licensed game installation");
 if(!skyrim&&!oblivion)throw std::runtime_error("No supported Skyrim.esm or Oblivion.esm master indexed");
 return preview_master(lib,oblivion?"oblivion.esm":"skyrim.esm",progress);
}
} // namespace sky::importer
