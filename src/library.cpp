#include "sky/library.hpp"
#include <algorithm>
#include <array>
#include <fstream>
#include <limits>
#include <new>
#include <stdexcept>
#include <system_error>
namespace sky::library {
namespace fs=std::filesystem;
namespace {
std::string fold(std::string s) {
 for(auto &c:s) if(c>='A'&&c<='Z')c=static_cast<char>(c-'A'+'a');
 return s;
}
bool inside(const fs::path& root,const fs::path& p) {
 auto r=root.begin(),i=p.begin();
 for(;r!=root.end();++r,++i) if(i==p.end()||*r!=*i)return false;
 return true;
}
bool regular_no_symlink(const fs::path& p) {
 std::error_code e; return fs::is_regular_file(fs::symlink_status(p,e)) && !e;
}
// Only used for ordering bounded previews. Every candidate still goes through
// BsaArchive::open; a misleading/zero flag cannot make a visual file invisible.
int archive_priority(const fs::path& p) {
 std::ifstream in(p,std::ios::binary);
 std::array<std::uint8_t,36> h{};
 if(!in.read(reinterpret_cast<char*>(h.data()),static_cast<std::streamsize>(h.size())))return 1;
 if(data::read_u32(h)!=0x00415342u)return 1;
 const auto version=data::read_u32(h,4);
 if(version<103||version>105)return 1;
 const auto flags=data::read_u32(h,32);
 return (flags&3u)?0:flags==0?1:2;
}
std::optional<fs::path> loose_path(const fs::path& root,std::string_view normalized,std::size_t cap) {
 fs::path cur=root;
 fs::path rel(normalized);
 for(auto c=rel.begin();c!=rel.end();++c) {
  fs::path match;std::size_t n=0,entries=0;std::error_code e;
  for(fs::directory_iterator it(cur,e),end;!e && it!=end;it.increment(e)) {
   if(++entries>cap)throw std::runtime_error("directory entry limit exceeded");
   if(fold(it->path().filename().string())==c->string()) {match=it->path();++n;}
  }
  if(e)throw std::runtime_error("directory traversal failed");
  if(n==0)return {};
  if(n>1)throw std::runtime_error("ambiguous case-insensitive loose asset path");
  auto st=fs::symlink_status(match,e);if(e||fs::is_symlink(st))throw std::runtime_error("symlinks are not permitted");
  auto next=c;++next;
  if(next!=rel.end()&&!fs::is_directory(st))return {};
  if(next==rel.end()&&!fs::is_regular_file(st))return {};
  cur=match;
 }
 auto canon=fs::canonical(cur);
 if(!inside(root,canon))throw std::runtime_error("loose asset escaped selected root");
 return canon;
}
}
Limits Limits::mobile_preview() {
 Limits limits;
 limits.max_total_metadata_bytes=96ull*1024*1024;
 limits.per_file.max_metadata_bytes=64ull*1024*1024;
 limits.per_file.max_record_bytes=16u*1024*1024;
 limits.max_asset_bytes=24ull*1024*1024;
 limits.per_file.max_entry_bytes=24u*1024*1024;
 return limits;
}
DataLibrary DataLibrary::open(const fs::path& folder,const Limits& limits) {
 return open_impl(folder,limits,{});
}
DataLibrary DataLibrary::open_focused(const fs::path& folder,std::string_view master_filename,const Limits& limits) {
 if(master_filename.find_first_of("/\\:")!=std::string_view::npos)
  throw std::invalid_argument("focused master must be a top-level filename");
 auto name=sky::data::normalize_asset_path(master_filename);
 const auto ext=fold(fs::path(name).extension().string());
 if(ext!=".esm"&&ext!=".esp"&&ext!=".esl")throw std::invalid_argument("focused master must be a plugin filename");
 return open_impl(folder,limits,std::optional<std::string>{std::move(name)});
}
DataLibrary DataLibrary::open_impl(const fs::path& folder,const Limits& limits,const std::optional<std::string>& focused_master) {
 DataLibrary lib;lib.limits_=limits;
 lib.root_=fs::canonical(folder);if(!fs::is_directory(lib.root_))throw std::runtime_error("not a directory");
 struct Candidate {fs::path path;std::string filename;bool archive=false;int priority=0;};
 std::vector<Candidate> files;
 std::size_t count=0;
 for(const auto& e:fs::directory_iterator(lib.root_)) {
  if(++count>limits.max_directory_entries)throw std::runtime_error("directory entry limit exceeded");
  if(!regular_no_symlink(e.path())) continue;
  const auto ext=fold(e.path().extension().string());
  if(ext==".esp"||ext==".esm"||ext==".esl"||ext==".bsa") {
   if(files.size()>=limits.max_files)throw std::runtime_error("data file count limit exceeded");
   auto filename=fold(e.path().filename().string());
   const bool archive=ext==".bsa";
   int priority=0;
   if(focused_master)priority=archive?1+archive_priority(e.path()):filename==*focused_master?0:4;
   files.push_back({e.path(),std::move(filename),archive,priority});
  }
 }
 if(focused_master) {
  const auto masters=std::count_if(files.begin(),files.end(),[&](const Candidate& c){return !c.archive&&c.filename==*focused_master;});
  if(masters!=1)throw std::runtime_error(masters==0?"focused master not found":"ambiguous focused master filename");
 }
 std::sort(files.begin(),files.end(),[](const auto& a,const auto& b){return a.priority!=b.priority?a.priority<b.priority:a.filename<b.filename;});
 for(const auto& candidate:files) {
  const auto& path=candidate.path;
  if(focused_master&&!candidate.archive&&candidate.filename!=*focused_master) {
   lib.deferred_.push_back({path.filename().string(),"base-master preview: other plugin not indexed"});continue;
  }
  const bool required=focused_master&&!candidate.archive;
  auto file_limits=limits.per_file;
  const auto remaining=limits.max_total_metadata_bytes?limits.max_total_metadata_bytes-lib.metadata_bytes_:std::numeric_limits<std::uint64_t>::max();
  // The parser caps logical metadata and temporary structures. The second
  // check below measures retained vector/string capacity (not allocator RSS).
  file_limits.max_metadata_bytes=std::min(file_limits.max_metadata_bytes,remaining);
  try {
   if(candidate.archive) {
    if(lib.archives_.size()>=limits.max_archives) throw std::runtime_error("archive count limit");
    file_limits.max_entry_bytes=static_cast<std::uint32_t>(std::min<std::uint64_t>(file_limits.max_entry_bytes,limits.max_asset_bytes));
    auto archive=sky::data::BsaArchive::open(path,file_limits);
    const auto bytes=archive.metadata_bytes();
    if(bytes>remaining)throw sky::data::DataError(sky::data::ErrorCode::limit,0,"aggregate retained archive index budget exceeded");
    lib.archives_.push_back(std::move(archive));lib.metadata_bytes_+=bytes;
   } else {
    if(lib.plugins_.size()>=limits.max_plugins)throw std::runtime_error("plugin count limit");
    auto plugin=sky::data::Plugin::open(path,file_limits);
    const auto bytes=plugin.metadata_bytes();
    if(bytes>remaining)throw sky::data::DataError(sky::data::ErrorCode::limit,0,"aggregate retained plugin index budget exceeded");
    lib.plugins_.push_back(std::move(plugin));lib.metadata_bytes_+=bytes;
   }
  } catch(const std::bad_alloc&) {throw;}
    catch(const sky::data::DataError& e){
     if(required)throw;
     if(focused_master&&e.code()==sky::data::ErrorCode::limit)lib.deferred_.push_back({path.filename().string(),e.what()});
     else lib.issues_.push_back({path.filename().string(),e.what()});
    }catch(const std::exception& e){if(required)throw;lib.issues_.push_back({path.filename().string(),e.what()});}
 }
 return lib;
}
std::optional<AssetOrigin> DataLibrary::resolve(std::string_view relative,std::optional<std::size_t> preferred) const {
 const auto normalized=sky::data::normalize_asset_path(relative);
 if(auto path=loose_path(root_,normalized,limits_.max_directory_entries))return AssetOrigin{AssetOrigin::Kind::Loose,*path,0,0};
 if(preferred) {
  if(*preferred>=archives_.size())throw std::out_of_range("archive selector");
  auto index=archives_.at(*preferred).find(normalized);
  if(index)return AssetOrigin{AssetOrigin::Kind::Bsa,archives_.at(*preferred).path(),*preferred,*index};
  return {};
 }
 std::optional<AssetOrigin> result;
 for(std::size_t i=0;i<archives_.size();++i)if(auto index=archives_[i].find(normalized)){
  if(result)throw std::runtime_error("ambiguous BSA resource; explicit archive selection required");
  result=AssetOrigin{AssetOrigin::Kind::Bsa,archives_[i].path(),i,*index};
 }
 return result;
}
sky::data::Bytes DataLibrary::read(std::string_view relative,std::optional<std::size_t> preferred) const {
 auto origin=resolve(relative,preferred);
 if(!origin){
  const bool deferred_archive=std::any_of(deferred_.begin(),deferred_.end(),[](const auto& issue){return fold(fs::path(issue.filename).extension().string())==".bsa";});
  throw std::runtime_error(deferred_archive?"asset not found in indexed Data subset; some archives were deferred by preview budget":"asset not found in selected Data library");
 }
 if(origin->kind==AssetOrigin::Kind::Bsa) {
  auto data=archives_.at(origin->archive_index).read(origin->entry_index);
  if(data.size()>limits_.max_asset_bytes)throw std::runtime_error("asset byte budget exceeded");
  return data;
 }
 std::error_code ec;
 auto size=fs::file_size(origin->file,ec);
 if(ec||size>limits_.max_asset_bytes)throw std::runtime_error("invalid/over-budget asset size");
 std::ifstream in(origin->file,std::ios::binary);
 if(!in)throw std::runtime_error("unable to open asset");
 sky::data::Bytes data(static_cast<std::size_t>(size));
 if(size&&!in.read(reinterpret_cast<char*>(data.data()),static_cast<std::streamsize>(size)))throw std::runtime_error("short asset read");
 if(in.peek()!=EOF)throw std::runtime_error("asset changed while reading");
 return data;
}
}
