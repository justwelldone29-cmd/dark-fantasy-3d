#include "sky/archive_import.hpp"
#include "rar_fixture.hpp"
#include <chrono>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <fcntl.h>
#include <unistd.h>

namespace fs=std::filesystem;
using namespace sky::data;
using namespace sky::data::fixtures;
using namespace sky::test;
namespace ai=sky::archiveimport;
namespace zi=sky::zipimport;
namespace {
int tests=0;
void check(bool c,const char* why){if(!c)throw std::runtime_error(why);}
template<class F> void test(const std::string& label,F f){f();++tests;std::cout<<"PASS "<<label<<'\n';}
template<class F> void rejects(F f){try{f();}catch(const DataError&){return;}throw std::runtime_error("invalid RAR accepted");}
Bytes str(std::string_view s){return Bytes(s.begin(),s.end());}
Bytes classic_master(){
    Bytes b,header,hedr;
    put_u32(hedr,std::bit_cast<std::uint32_t>(1.0f));put_u32(hedr,0);put_u32(hedr,0x800);
    put_subrecord(header,fourcc("HEDR"),hedr);
    put_u32(b,fourcc("TES4"));put_u32(b,static_cast<std::uint32_t>(header.size()));put_u32(b,1);put_u32(b,0);put_u32(b,0);put_bytes(b,header);
    return b;
}
struct Temp {
    fs::path dir,archive,imports;
    Temp(){auto n=std::chrono::steady_clock::now().time_since_epoch().count();dir=fs::temp_directory_path()/("sky_rar_test_"+std::to_string(n));check(fs::create_directory(dir),"temp dir");archive=dir/"test.rar";imports=dir/"imports";fs::create_directories(imports/"existing/Data");write_test_file(imports/"existing/Data/keep",str("prior"));}
    ~Temp(){std::error_code e;fs::remove_all(dir,e);}
    std::size_t count()const{std::size_t n=0;for(auto& x:fs::directory_iterator(imports)){check(!x.path().filename().string().starts_with(".staging-"),"staging leaked");++n;}check(fs::exists(imports/"existing/Data/keep"),"previous import lost");return n;}
};
struct Fd{int fd=-1;explicit Fd(int n):fd(n){check(n>=0,"test fd open");}~Fd(){::close(fd);}};
Bytes read_file(const fs::path& p){std::ifstream f(p,std::ios::binary);check(static_cast<bool>(f),"output missing");return Bytes(std::istreambuf_iterator<char>(f),{});}
zi::Result import(Temp& t,const Bytes& b,const zi::Limits& l={},zi::ProgressCallback cb={},zi::CancelCallback cancel={}){
    write_test_file(t.archive,b);Fd f(::open(t.archive.c_str(),O_RDONLY));check(::lseek(f.fd,7,SEEK_SET)==7,"seek original");
    try{auto result=ai::import_game_fd(f.fd,t.imports,l,std::move(cb),std::move(cancel));check(::lseek(f.fd,0,SEEK_CUR)==7,"borrowed position changed");return result;}
    catch(...){check(::lseek(f.fd,0,SEEK_CUR)==7,"failed import changed borrowed cursor");throw;}
}
}
int main(){try{
    Temp t;
    for(bool v5:{false,true}){
        const std::string which=v5?"RAR5: ":"RAR4: ";
        const auto make=[&](std::vector<RarFixtureMember> members,std::uint16_t flags=0){return make_rar_fixture_entries(members,v5,flags);};
        const RarFixtureMember master{"Wrapper/Game/Data/Oblivion.esm",classic_master()};
        test(which+"classic nested Data, exact bytes and selected only",[&]{
            const Bytes bsa=make_test_bsa(103),loose(700000,0x4c);
            zi::Progress last;std::size_t calls=0;
            const auto before=t.count();
            const auto archive=make({master,{"Wrapper/Game/Data/Oblivion - Meshes.bsa",bsa},
              {"Wrapper/Game/Data/Meshes/test.nif",loose},{"Wrapper/Game/Data/Scripts/test.pex",{}},
              {"Wrapper/Game/Data/SKSE/Plugins/x.dll",str("not code")},{"Wrapper/Game/Oblivion.exe",str("not code")}});
            const auto result=import(t,archive,{},[&](const auto& p){check(p.bytes_done>=last.bytes_done,"progress monotonic");last=p;++calls;});
            check(result.game==zi::Game::oblivion&&result.master_filename=="oblivion.esm"&&result.archive_data_root=="wrapper/game/data","classic root identification");
            check(result.extracted_files==4&&result.skipped_files==2&&t.count()==before+1,"selection count failed");
            check(read_file(result.data_directory/"oblivion.esm")==master.bytes&&read_file(result.data_directory/"meshes/test.nif")==loose,"selected payload differs");
            check(read_file(result.data_directory/"scripts/test.pex").empty(),"empty file failed");
            check(!fs::exists(result.data_directory/"skse")&&!fs::exists(result.data_directory/"oblivion.exe"),"native executable copied");
            check(last.bytes_done==last.bytes_total&&last.files_done==last.files_total&&calls>=2,"progress end mismatch");
            check(BsaArchive::open(result.data_directory/"oblivion - meshes.bsa").read("test/probe.txt")==str("Native archive probe\n"),"native BSA103 verification");
        });
        test(which+"Skyrim family master at archive root",[&]{
            auto r=import(t,make({{"Skyrim.esm",make_test_plugin()},{"root.bsa",make_test_bsa(105)}}));
            check(r.game==zi::Game::skyrim&&r.master_filename=="skyrim.esm"&&r.archive_data_root.empty(),"Skyrim root result");
        });
        test(which+"traversal rejected globally and no partial commit",[&]{
            auto n=t.count();for(auto name:{"../escape.exe","/absolute.exe","C:\\bad.exe","folder//a.exe","folder/../b.exe"})
                rejects([&]{(void)import(t,make({master,{name,str("skip")}}));});
            check(t.count()==n&&!fs::exists(t.dir/"escape.exe"),"traversal output");
        });
        test(which+"normalized duplicate, file parent and mixed masters rejected",[&]{
            auto n=t.count();rejects([&]{(void)import(t,make({master,{"Wrapper/Game/Data/Textures/A.dds",{1}},{"wrapper/game/data/TEXTURES/a.DDS",{2}}}));});
            rejects([&]{(void)import(t,make({master,{"Wrapper/Game/Data/textures",{1}},{"Wrapper/Game/Data/textures/a.dds",{2}}}));});
            rejects([&]{(void)import(t,make({master,{"Skyrim/Data/skyrim.esm",make_test_plugin()}}));});
            rejects([&]{(void)import(t,make({{"other.esm",make_test_plugin()}}));});
            check(t.count()==n,"rejected inventory left commit");
        });
        test(which+"symlink/special member rejected",[&]{
            auto n=t.count();rejects([&]{(void)import(t,make({master,{"outside/link.exe",str("target"),0120777u}}));});
            rejects([&]{(void)import(t,make({master,{"outside/fifo",{},0010600u}}));});check(t.count()==n,"special member left commit");
        });
        test(which+"volumes, split members, bad header/member CRC, truncation rejected",[&]{
            auto n=t.count();rejects([&]{(void)import(t,make({master},1));});
            auto split=master;split.additional_header_flags=v5?8:1;rejects([&]{(void)import(t,make({split}));});
            auto bad=RarFixtureMember{"Wrapper/Game/Data/textures/bad.dds",str("synthetic corrupt checksum"),0100600u,true};
            rejects([&]{(void)import(t,make({master,bad}));});
            auto damaged=make({master});damaged[v5?8:7]^=1;rejects([&]{(void)import(t,damaged);});
            auto truncated=make({master});truncated.pop_back();rejects([&]{(void)import(t,truncated);});
            check(t.count()==n,"corrupt archive left staging/commit");
        });
        test(which+"bounded unpacked count/metadata and master framing",[&]{
            auto n=t.count();const auto archive=make({master,{"outside.exe",Bytes(5000,1)}});
            zi::Limits l;l.max_total_output_bytes=1000;rejects([&]{(void)import(t,archive,l);});
            l={};l.max_entry_bytes=1000;rejects([&]{(void)import(t,archive,l);});
            l={};l.max_entries=1;rejects([&]{(void)import(t,archive,l);});
            l={};l.max_metadata_bytes=100;rejects([&]{(void)import(t,archive,l);});
            rejects([&]{(void)import(t,make({{master.name,make_test_plugin()}}));});
            check(t.count()==n,"limits/framing rejection left commit");
        });
        test(which+"cancel during extraction cleans only current attempt",[&]{
            auto n=t.count();bool stop=false;
            rejects([&]{(void)import(t,make({master,{"Wrapper/Game/Data/meshes/x.nif",Bytes(300000,5)}}),{},[&](const auto&){stop=true;},[&]{return stop;});});
            check(t.count()==n,"cancel left staging/commit or deleted old import");
        });
    }
    std::cout<<tests<<" original RAR import checks passed\n";
}catch(const std::exception& e){std::cerr<<"test failure: "<<e.what()<<'\n';return 1;}}
