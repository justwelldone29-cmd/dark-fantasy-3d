#include "sky/zip_import.hpp"
#include "sky/data_fixture.hpp"
#include "sky/data.hpp"
#include <algorithm>
#include <chrono>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <vector>
#include <zlib.h>
#include <fcntl.h>
#include <unistd.h>

namespace fs=std::filesystem;
using namespace sky::data;
using namespace sky::data::fixtures;
namespace zi=sky::zipimport;
namespace {
int tests=0;
void check(bool c,const char* why){if(!c)throw std::runtime_error(why);}
template<class F> void test(const char* label,F f){f();++tests;std::cout<<"PASS "<<label<<'\n';}
template<class F> void rejects(F f,ErrorCode code){try{f();}catch(const DataError& e){if(e.code()!=code)throw std::runtime_error(std::string("wrong error: ")+e.what());return;}throw std::runtime_error("invalid ZIP accepted");}
template<class F> void rejects_text(F f,ErrorCode code,std::string_view expected){try{f();}catch(const DataError& e){if(e.code()!=code||std::string_view(e.what()).find(expected)==std::string_view::npos)throw std::runtime_error(std::string("wrong diagnostic: ")+e.what());return;}throw std::runtime_error("invalid ZIP accepted");}
Bytes str(std::string_view s){return Bytes(s.begin(),s.end());}
struct Member{
    std::string name;Bytes payload;
    bool deflate=false,descriptor=false,wide=false,wrong_crc=false,descriptor_unsigned=false;
    std::uint32_t attrs=0;
    std::string local_name;std::uint16_t flags_extra=0,method_override=0;
    Member(std::string n,Bytes b,bool d=false,bool desc=false,bool w=false):name(std::move(n)),payload(std::move(b)),deflate(d),descriptor(desc),wide(w){}
};
Bytes deflate_raw(const Bytes& data){
    z_stream z{};check(deflateInit2(&z,Z_BEST_SPEED,Z_DEFLATED,-MAX_WBITS,8,Z_DEFAULT_STRATEGY)==Z_OK,"deflate init");
    Bytes out(compressBound(static_cast<uLong>(data.size()))+32);
    z.next_in=const_cast<Bytef*>(data.data());z.avail_in=static_cast<uInt>(data.size());z.next_out=out.data();z.avail_out=static_cast<uInt>(out.size());
    check(deflate(&z,Z_FINISH)==Z_STREAM_END,"deflate fixture");out.resize(z.total_out);deflateEnd(&z);return out;
}
struct Built{Bytes bytes;std::uint64_t base=0;};
Built zip(const std::vector<Member>& members,bool zip64=false,std::uint64_t base=0){
    Bytes b,cd;
    for(const auto& m:members){
        const auto local=base+b.size();auto stored=m.deflate?deflate_raw(m.payload):m.payload;
        auto crc=static_cast<std::uint32_t>(crc32(0L,m.payload.data(),static_cast<uInt>(m.payload.size())));if(m.wrong_crc)crc^=1;
        const auto flags=static_cast<std::uint16_t>((m.descriptor?8u:0u)|0x800u|m.flags_extra);
        const auto method=m.method_override?m.method_override:static_cast<std::uint16_t>(m.deflate?8:0);
        const auto version=static_cast<std::uint16_t>(m.wide||zip64?45:20);
        const auto u=static_cast<std::uint32_t>(m.payload.size()),c=static_cast<std::uint32_t>(stored.size());
        const auto& lname=m.local_name.empty()?m.name:m.local_name;
        Bytes lextra;
        if(m.wide){put_u16(lextra,1);put_u16(lextra,16);put_u64(lextra,m.descriptor?0u:u);put_u64(lextra,m.descriptor?0u:c);}
        put_u32(b,0x04034b50u);put_u16(b,version);put_u16(b,flags);put_u16(b,method);put_u32(b,0);put_u32(b,m.descriptor?0u:crc);
        put_u32(b,m.wide?0xffffffffu:(m.descriptor?0u:c));put_u32(b,m.wide?0xffffffffu:(m.descriptor?0u:u));
        put_u16(b,static_cast<std::uint16_t>(lname.size()));put_u16(b,static_cast<std::uint16_t>(lextra.size()));put_text(b,lname);put_bytes(b,lextra);put_bytes(b,stored);
        if(m.descriptor){if(!m.descriptor_unsigned)put_u32(b,0x08074b50u);put_u32(b,crc);if(m.wide){put_u64(b,c);put_u64(b,u);}else{put_u32(b,c);put_u32(b,u);}}
        Bytes extra;
        if(m.wide||zip64){
            const std::uint16_t n=static_cast<std::uint16_t>((m.wide?16:0)+(zip64?8:0));put_u16(extra,1);put_u16(extra,n);
            if(m.wide){put_u64(extra,u);put_u64(extra,c);}if(zip64)put_u64(extra,local);
        }
        put_u32(cd,0x02014b50u);put_u16(cd,static_cast<std::uint16_t>(0x0300u|version));put_u16(cd,version);put_u16(cd,flags);put_u16(cd,method);put_u32(cd,0);put_u32(cd,crc);
        put_u32(cd,m.wide?0xffffffffu:c);put_u32(cd,m.wide?0xffffffffu:u);put_u16(cd,static_cast<std::uint16_t>(m.name.size()));put_u16(cd,static_cast<std::uint16_t>(extra.size()));put_u16(cd,0);put_u16(cd,0);put_u16(cd,0);put_u32(cd,m.attrs);put_u32(cd,zip64?0xffffffffu:static_cast<std::uint32_t>(local));put_text(cd,m.name);put_bytes(cd,extra);
    }
    const auto offset=base+b.size();const auto size=cd.size();put_bytes(b,cd);
    if(zip64){const auto zoff=base+b.size();put_u32(b,0x06064b50u);put_u64(b,44);put_u16(b,45);put_u16(b,45);put_u32(b,0);put_u32(b,0);put_u64(b,members.size());put_u64(b,members.size());put_u64(b,size);put_u64(b,offset);
        put_u32(b,0x07064b50u);put_u32(b,0);put_u64(b,zoff);put_u32(b,1);}
    put_u32(b,0x06054b50u);put_u16(b,0);put_u16(b,0);put_u16(b,zip64?0xffffu:static_cast<std::uint16_t>(members.size()));put_u16(b,zip64?0xffffu:static_cast<std::uint16_t>(members.size()));put_u32(b,zip64?0xffffffffu:static_cast<std::uint32_t>(size));put_u32(b,zip64?0xffffffffu:static_cast<std::uint32_t>(offset));put_u16(b,0);
    return {std::move(b),base};
}
struct Temp{
    fs::path dir,archive,imports;
    Temp(){const auto n=std::chrono::steady_clock::now().time_since_epoch().count();dir=fs::temp_directory_path()/("sky_zip_test_"+std::to_string(n));check(fs::create_directory(dir),"temp dir");archive=dir/"test.zip";imports=dir/"imports";fs::create_directories(imports/"import-existing/Data");write_test_file(imports/"import-existing/Data/keep",str("prior"));}
    ~Temp(){std::error_code e;fs::remove_all(dir,e);}
    void write(const Built& b){std::ofstream f(archive,std::ios::binary|std::ios::trunc);check(static_cast<bool>(f),"fixture open");f.seekp(static_cast<std::streamoff>(b.base));f.write(reinterpret_cast<const char*>(b.bytes.data()),static_cast<std::streamsize>(b.bytes.size()));check(static_cast<bool>(f),"fixture write");}
    std::size_t count()const{std::size_t n=0;for(auto& x:fs::directory_iterator(imports)){check(!x.path().filename().string().starts_with(".staging-"),"staging leaked");++n;}check(fs::exists(imports/"import-existing/Data/keep"),"previous import lost");return n;}
};
struct Fd{int fd=-1;explicit Fd(int n):fd(n){check(n>=0,"test fd open");}~Fd(){::close(fd);}};
Bytes read_file(const fs::path& p){std::ifstream f(p,std::ios::binary);check(static_cast<bool>(f),"output missing");return Bytes(std::istreambuf_iterator<char>(f),{});}
zi::Result import(Temp& t,const Built& b,const zi::Limits& l={},zi::ProgressCallback cb={},zi::CancelCallback cancel={}){
    t.write(b);Fd f(::open(t.archive.c_str(),O_RDONLY));check(::lseek(f.fd,7,SEEK_SET)==7,"seek original");auto result=zi::import_fd(f.fd,t.imports,l,std::move(cb),std::move(cancel));check(::lseek(f.fd,0,SEEK_CUR)==7,"borrowed position changed");return result;
}
Member master(std::string path="Skyrim.esm"){return Member(std::move(path),make_test_plugin());}
Member oblivion_master(std::string path="Oblivion.esm"){
    Bytes b,header,hedr,body,name;
    put_u32(hedr,std::bit_cast<std::uint32_t>(1.0f));put_u32(hedr,2);put_u32(hedr,0x801u);
    put_subrecord(header,fourcc("HEDR"),hedr);
    auto rec=[&](std::uint32_t type,const Bytes& payload,std::uint32_t id,std::uint32_t flags){
        put_u32(b,type);put_u32(b,static_cast<std::uint32_t>(payload.size()));put_u32(b,flags);put_u32(b,id);put_u32(b,0);put_bytes(b,payload);
    };
    rec(fourcc("TES4"),header,0,1);put_text(name,"InventedOblivionStatic",true);put_subrecord(body,fourcc("EDID"),name);rec(fourcc("STAT"),body,0x800,0);
    return Member(std::move(path),std::move(b),true);
}
}
int main(){try{
    Temp t;
    test("wrapped whole game: stored/deflate/descriptor selective import",[&]{
        auto p=master("Outer/Skyrim Special Edition/Data/Skyrim.esm");
        Member dir("Outer/Skyrim Special Edition/Data/",{});dir.attrs=0x41ed0010u;
        std::vector<Member> members{dir,p,{"Outer/Skyrim Special Edition/Data/Skyrim - Meshes.bsa",str("BSA placeholder"),true,true},
            {"Outer/Skyrim Special Edition/Data/Meshes/A.nif",Bytes(900000,0x5a),true,true},
            {"Outer/Skyrim Special Edition/Data/textures/A.dds",str("DDS fixture"),true},
            {"Outer/Skyrim Special Edition/Data/Scripts/x.pex",{}},
            {"Outer/Skyrim Special Edition/Data/SKSE/Plugins/x.dll",str("skip")},
            {"Outer/Skyrim Special Edition/SkyrimSE.exe",str("skip")},{"Outer/readme.txt",str("skip")}};
        members[3].descriptor_unsigned=true;
        zi::Progress last;std::size_t calls=0;
        const auto before=t.count();auto r=import(t,zip(members),{},[&](const zi::Progress& x){check(x.bytes_done>=last.bytes_done,"progress monotonic");last=x;++calls;});
        check(r.archive_data_root=="outer/skyrim special edition/data"&&r.extracted_files==5&&r.skipped_files==3,"import counts/root");
        check(r.game==zi::Game::skyrim&&r.master_filename=="skyrim.esm","Skyrim family report");
        check(fs::is_directory(r.data_directory)&&t.count()==before+1,"unique committed import");
        check(read_file(r.data_directory/"skyrim.esm")==p.payload,"master bytes");
        check(read_file(r.data_directory/"meshes/a.nif")==members[3].payload,"streamed deflate exact bytes");
        check(read_file(r.data_directory/"textures/a.dds")==members[4].payload&&read_file(r.data_directory/"scripts/x.pex").empty(),"loose bytes");
        check(!fs::exists(r.data_directory/"skse")&&!fs::exists(r.data_directory/"skyrimse.exe"),"no native binaries extracted");
        check(last.bytes_done==r.extracted_bytes&&last.bytes_done==last.bytes_total&&last.files_done==last.files_total&&calls>=2,"progress end");
        auto indexed=Plugin::open(r.data_directory/"skyrim.esm");check(indexed.records().size()==2,"native plugin parse after import");
    });
    test("ZIP64 true greater-than-4GiB sparse offsets, descriptors and root files",[&]{
        auto p=master();p.wide=true;p.descriptor=true;p.deflate=true;
        Member bsa("Root.bsa",make_test_bsa(105),false,false,true);
        auto archive=zip({p,bsa},true,(1ull<<32)+123);
        auto r=import(t,archive);check(fs::file_size(t.archive)>(1ull<<32),"fixture really has >4GiB logical offset");
        check(r.archive_data_root.empty()&&r.extracted_files==2,"root import");
        check(read_file(r.data_directory/"skyrim.esm")==p.payload,"ZIP64 plugin");
        auto a=BsaArchive::open(r.data_directory/"root.bsa");check(a.read("test/probe.txt")==str("Native archive probe\n"),"ZIP64 BSA native parse");
    });
    test("missing/ambiguous Skyrim root and duplicate normalized paths",[&]{
        auto n=t.count();rejects([&]{import(t,zip({{"not.esm",make_test_plugin()}}));},ErrorCode::missing);
        rejects([&]{import(t,zip({master("A/Data/Skyrim.esm"),master("B/Data/Skyrim.esm")}));},ErrorCode::malformed);
        rejects([&]{import(t,zip({master(),{"textures/A.dds",{1}},{"TEXTURES\\a.DDS",{2}}}));},ErrorCode::malformed);
        check(t.count()==n,"prior imports unchanged");
    });
    test("traversal, special files, file parent conflicts even for skipped members",[&]{
        auto n=t.count();for(auto name:{"../escape.exe","/absolute.exe","C:\\bad.exe","folder//a.exe","folder/../b.exe"})
            rejects([&]{import(t,zip({master(),{name,{}}}));},ErrorCode::malformed);
        Member symlink("outside/link.exe",str("target"));symlink.attrs=0xa1ff0000u;
        rejects([&]{import(t,zip({master(),symlink}));},ErrorCode::malformed);
        Member fifo("pipe",{});fifo.attrs=0x11a40000u;
        rejects([&]{import(t,zip({master(),fifo}));},ErrorCode::malformed);
        rejects([&]{import(t,zip({master(),{"textures",{1}},{"textures/a.dds",{2}}}));},ErrorCode::malformed);
        check(t.count()==n&&!fs::exists(t.dir/"escape.exe"),"no traversal output");
    });
    test("local mismatch, CRC failure after partial output, invalid master",[&]{
        auto n=t.count();Member m("textures/a.dds",str("bad"));m.local_name="textures/b.dds";
        rejects([&]{import(t,zip({master(),m}));},ErrorCode::malformed);
        m.local_name.clear();m.wrong_crc=true;m.deflate=true;
        rejects([&]{import(t,zip({master(),m}));},ErrorCode::malformed);
        rejects([&]{import(t,zip({{"skyrim.esm",str("not a plugin")}}));},ErrorCode::truncated);
        check(t.count()==n,"failed partial output cleaned");
    });
    test("unsupported selected method, encryption, truncated ZIP",[&]{
        auto n=t.count();Member m("textures/a.dds",str("bad"));m.method_override=12;
        rejects([&]{import(t,zip({master(),m}));},ErrorCode::unsupported);
        m.method_override=0;m.flags_extra=1;
        rejects([&]{import(t,zip({master(),m}));},ErrorCode::unsupported);
        auto b=zip({master()});b.bytes.pop_back();rejects([&]{import(t,b);},ErrorCode::malformed);
        check(t.count()==n,"no failed output");
    });
    test("explicit RAR/7z format, split and incomplete ZIP diagnostics",[&]{
        const auto n=t.count();
        rejects_text([&]{import(t,{{0x52,0x61,0x72,0x21,0x1a,0x07,0},0});},ErrorCode::unsupported,"RAR archive detected");
        rejects_text([&]{import(t,{{0x52,0x61,0x72,0x21,0x1a,0x07,1,0},0});},ErrorCode::unsupported,"RAR archive detected");
        rejects_text([&]{import(t,{{0x37,0x7a,0xbc,0xaf,0x27,0x1c},0});},ErrorCode::unsupported,"7z archive detected");
        rejects_text([&]{import(t,{{0x50,0x4b,0x07,0x08},0});},ErrorCode::unsupported,"split ZIP part detected");
        rejects_text([&]{import(t,{{0x50,0x4b,0x30,0x30},0});},ErrorCode::unsupported,"split ZIP part detected");
        rejects_text([&]{import(t,{{0x50,0x4b,0x03,0x04},0});},ErrorCode::truncated,"ZIP end record missing");
        auto b=zip({master()});b.bytes.pop_back();
        rejects_text([&]{import(t,b);},ErrorCode::malformed,"incomplete, damaged, or a split volume");
        b=zip({master()});b.bytes[b.bytes.size()-22+4]=1; // EOCD disk number
        rejects_text([&]{import(t,b);},ErrorCode::unsupported,"split or multidisk ZIP");
        rejects_text([&]{import(t,{Bytes(32,0x55),0});},ErrorCode::unsupported,"unrecognized archive format");
        check(t.count()==n,"unsupported formats leave no import");
    });
    test("classic Oblivion ZIP root, format report and BSA103 resources",[&]{
        const auto n=t.count();
        const auto m=oblivion_master("Wrapper/Oblivion/Data/Oblivion.esm");
        auto r=import(t,zip({m,{"Wrapper/Oblivion/Data/Oblivion - Meshes.bsa",make_test_bsa(103)},
             {"Wrapper/Oblivion/Data/Meshes/Animation.kf",str("KF placeholder")},{"Wrapper/Oblivion/Data/Music/track.mp3",str("opaque test data")},
             {"Wrapper/Oblivion/Data/Menus/menu.xml",str("<technical/>")},{"Wrapper/Oblivion/Oblivion.exe",{1,2}},
             {"Wrapper/Oblivion/Data/OBSE/Plugins/x.dll",{3,4}}},true));
        check(r.game==zi::Game::oblivion&&r.master_filename=="oblivion.esm"&&r.archive_data_root=="wrapper/oblivion/data","Oblivion root/report");
        check(r.extracted_files==5&&r.skipped_files==2&&t.count()==n+1,"Oblivion selective import");
        const auto p=Plugin::open(r.data_directory/r.master_filename);check(p.header().format==PluginFormat::Oblivion&&p.records().size()==2,"classic plugin reparse");
        const auto a=BsaArchive::open(r.data_directory/"oblivion - meshes.bsa");check(a.header().version==103&&a.read("test/probe.txt")==str("Native archive probe\n"),"Oblivion BSA103 archive reparse");
        check(read_file(r.data_directory/"meshes/animation.kf")==str("KF placeholder")&&read_file(r.data_directory/"menus/menu.xml")==str("<technical/>"),"Oblivion loose resources retained");
        check(!fs::exists(r.data_directory/"obse"),"native executable plugins skipped");
        rejects_text([&]{import(t,zip({{"Data/Other.esm",make_test_plugin()}}));},ErrorCode::missing,"Skyrim.esm or Oblivion.esm not found");
        rejects_text([&]{import(t,zip({master(),oblivion_master()}));},ErrorCode::malformed,"multiple supported masters");
        rejects_text([&]{import(t,zip({master("Oblivion.esm")}));},ErrorCode::malformed,"master filename and TES4 record framing disagree");
        rejects_text([&]{import(t,zip({oblivion_master("Skyrim.esm")}));},ErrorCode::malformed,"master filename and TES4 record framing disagree");
        check(t.count()==n+1,"ambiguous/mislabeled game archives leave no import");
    });
    test("archive/count/path/entry/total/metadata limits",[&]{
        auto n=t.count();auto b=zip({master(),{"textures/a.dds",Bytes(256,0)}});zi::Limits l;l.max_zip_bytes=1;
        rejects([&]{import(t,b,l);},ErrorCode::limit);l={};l.max_entries=1;
        rejects([&]{import(t,b,l);},ErrorCode::limit);l={};l.max_entry_bytes=255;
        rejects([&]{import(t,b,l);},ErrorCode::limit);l={};l.max_total_output_bytes=256;
        rejects([&]{import(t,b,l);},ErrorCode::limit);l={};l.max_name_bytes=3;
        rejects([&]{import(t,b,l);},ErrorCode::limit);l={};l.max_path_depth=1;
        rejects([&]{import(t,b,l);},ErrorCode::limit);l={};l.max_metadata_bytes=10;
        rejects([&]{import(t,b,l);},ErrorCode::limit);check(t.count()==n,"limits leave no staging");
    });
    test("cancellation and nonseekable descriptors",[&]{
        auto n=t.count();bool stop=false;
        rejects([&]{import(t,zip({master()}),{},[&](const zi::Progress&){stop=true;},[&]{return stop;});},ErrorCode::io);
        check(t.count()==n,"cancelled staging removed");
        int p[2];check(::pipe(p)==0,"pipe");Fd in(p[0]),out(p[1]);
        rejects([&]{zi::import_fd(in.fd,t.imports);},ErrorCode::unsupported);
    });
    std::cout<<tests<<" ZIP import tests passed (synthetic only)\n";return 0;
}catch(const std::exception& e){std::cerr<<"FAIL "<<e.what()<<'\n';return 1;}}
