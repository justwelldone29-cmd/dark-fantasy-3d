#include "sky/library.hpp"
#include <algorithm>
#include <fstream>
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
DataLibrary DataLibrary::open(const fs::path& folder,const Limits& limits) {
 DataLibrary lib;lib.limits_=limits;
 lib.root_=fs::canonical(folder);if(!fs::is_directory(lib.root_))throw std::runtime_error("not a directory");
 std::vector<fs::path> files;
 std::size_t count=0;
 for(const auto& e:fs::directory_iterator(lib.root_)) {
  if(++count>limits.max_directory_entries)throw std::runtime_error("directory entry limit exceeded");
  if(!regular_no_symlink(e.path())) continue;
  const auto ext=fold(e.path().extension().string());
  if(ext==".esp"||ext==".esm"||ext==".esl"||ext==".bsa") {
   if(files.size()>=limits.max_files)throw std::runtime_error("data file count limit exceeded");
   files.push_back(e.path());
  }
 }
 std::sort(files.begin(),files.end(),[](auto& a,auto& b){return fold(a.filename().string())<fold(b.filename().string());});
 for(auto& path:files) {
  auto ext=fold(path.extension().string());
  try {
   if(ext==".bsa") {
    if(lib.archives_.size()>=limits.max_archives) throw std::runtime_error("archive count limit");
    auto archive_limits=limits.per_file; archive_limits.max_entry_bytes=static_cast<std::uint32_t>(std::min<std::uint64_t>(archive_limits.max_entry_bytes,limits.max_asset_bytes)); lib.archives_.push_back(sky::data::BsaArchive::open(path,archive_limits));
   } else {
    if(lib.plugins_.size()>=limits.max_plugins)throw std::runtime_error("plugin count limit");
    lib.plugins_.push_back(sky::data::Plugin::open(path,limits.per_file));
   }
  } catch(const std::exception& e){lib.issues_.push_back({path.filename().string(),e.what()});}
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
 auto origin=resolve(relative,preferred);if(!origin)throw std::runtime_error("asset not found in selected Data library");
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
