#include "sky/library.hpp"
#include "sky/data_fixture.hpp"
#include <chrono>
#include <filesystem>
#include <iostream>
#include <stdexcept>

namespace fs=std::filesystem;
using namespace sky;
namespace {
void require(bool ok,const char* why){if(!ok)throw std::runtime_error(why);}
struct Temp{fs::path dir;Temp(){dir=fs::temp_directory_path()/("sky-memory-"+std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));require(fs::create_directory(dir),"temp dir");}~Temp(){std::error_code e;fs::remove_all(dir,e);}};
data::Bytes plugin(std::uint32_t records){
 auto b=data::fixtures::make_test_plugin();
 for(std::uint32_t i=0;i<records;++i)data::fixtures::put_record(b,data::fourcc("STAT"),{},0x1000u+i);
 return b;
}
void archive(const fs::path& filename,std::string_view folder,std::string_view ext,std::size_t count,bool wrong_flags=false){
 std::vector<data::fixtures::ArchiveFile> files;files.reserve(count);
 for(std::size_t i=0;i<count;++i)files.push_back({std::string(folder)+"/file_"+std::to_string(i)+std::string(ext),{1,2,3,4}});
 auto b=data::fixtures::make_test_archive(files,103);
 if(wrong_flags){b[32]=0;b[33]=1;b[34]=0;b[35]=0;}
 data::fixtures::write_test_file(filename,b);
}
}
int main(){try{
 Temp t;
 data::fixtures::write_test_file(t.dir/"Skyrim.esm",plugin(180000));
 const auto dlc=plugin(6000);
 for(int i=0;i<10;++i)data::fixtures::write_test_file(t.dir/("Addon"+std::to_string(i)+".esp"),dlc);
 for(int i=0;i<14;++i)archive(t.dir/("a_misc"+std::to_string(i)+".bsa"),"misc/technical"+std::to_string(i),".bin",1100);
 archive(t.dir/"z_visual_meshes.bsa","meshes/probe",".nif",1100);
 archive(t.dir/"z_visual_textures.bsa","textures/probe",".dds",1100);
 archive(t.dir/"a_misflagged.bsa","meshes/misflagged",".nif",1100,true);
 auto full=library::DataLibrary::open(t.dir);
 require(full.plugins().size()==11&&full.archives().size()==17&&full.issues().empty()&&full.deferred().empty(),"full eager inventory must be unchanged");
 const data::Plugin* master=nullptr;
 for(auto& p:full.plugins())if(p.path().filename()=="Skyrim.esm")master=&p;
 require(master&&master->records().size()==180002,"synthetic master record count");
 auto copy=*master;
 require(copy.records().data()==master->records().data()&&copy.groups().data()==master->groups().data()&&&copy.header()==&master->header(),"plugin copies must share immutable index allocations");
 require(copy.read_record(copy.records().size()-1).bytes.empty(),"shared copy lazy record");
 std::uint64_t visual_bytes=0;
 for(const auto& a:full.archives())if((a.header().content_flags&3u)!=0)visual_bytes+=a.metadata_bytes();
 require(visual_bytes>0&&full.metadata_bytes()>master->metadata_bytes(),"retained metadata statistics");
 std::cout<<"PASS full inventory: 11 plugins / 17 BSA, 240022 synthetic records, 18700 entries, estimated retained "<<full.metadata_bytes()<<" bytes; plugin copy shares "<<master->metadata_bytes()<<" bytes\n";
 auto focused=library::DataLibrary::open_focused(t.dir,"SKYRIM.ESM");
 require(focused.plugins().size()==1&&focused.archives().size()==17&&focused.deferred().size()==10&&focused.issues().empty(),"focused preview with roomy budget");
 require(focused.read("meshes/misflagged/file_0.nif")==data::Bytes({1,2,3,4}),"advisory archive flags must not exclude visual assets");
 require(focused.metadata_bytes()<full.metadata_bytes(),"focused index retains less metadata");
 std::cout<<"PASS focused inventory: only master, all 17 BSA incl misleading flags, estimated retained "<<focused.metadata_bytes()<<" bytes\n";
 auto limits=library::Limits::mobile_preview();limits.max_total_metadata_bytes=master->metadata_bytes()+visual_bytes+4096;
 auto bounded=library::DataLibrary::open_focused(t.dir,"Skyrim.esm",limits);
 require(bounded.metadata_bytes()<=limits.max_total_metadata_bytes&&bounded.plugins().size()==1&&!bounded.archives().empty(),"focused aggregate budget");
 require((bounded.archives().front().header().content_flags&3u)!=0,"visual archives prioritized without omitting by flag");
 require(bounded.archives().size()<17&&bounded.deferred().size()>10,"budget deferral reported");
 std::cout<<"PASS bounded preview: "<<bounded.archives().size()<<"/17 BSA indexed, "<<bounded.deferred().size()<<" intentional/budget deferrals; estimate "<<bounded.metadata_bytes()<<" / "<<limits.max_total_metadata_bytes<<" bytes\n";
 limits.max_total_metadata_bytes=128;bool refused=false;
 try{(void)library::DataLibrary::open_focused(t.dir,"Skyrim.esm",limits);}catch(const data::DataError& e){refused=e.code()==data::ErrorCode::limit;}
 require(refused,"required master outside budget must fail explicitly");
 return 0;
}catch(const std::exception& e){std::cerr<<"FAIL "<<e.what()<<'\n';return 1;}}
