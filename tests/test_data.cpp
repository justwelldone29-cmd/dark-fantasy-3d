#include "sky/data.hpp"
#include "sky/data_fixture.hpp"
#include <algorithm>
#include <bit>
#include <chrono>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>
#include <string_view>
#include <zlib.h>
#if defined(__unix__) || defined(__ANDROID__) || defined(__APPLE__)
#include <fcntl.h>
#include <unistd.h>
#define SKY_TEST_POSIX_FD 1
#else
#define SKY_TEST_POSIX_FD 0
#endif

using namespace sky::data;
using namespace sky::data::fixtures;
namespace {
int tests=0;
void check(bool value,const char* why){if(!value)throw std::runtime_error(why);}
template<class F> void test(const char* name,F&& f){
    f(); ++tests; std::cout<<"PASS "<<name<<'\n';
}
template<class F> void rejects(F&& f,ErrorCode code){
    try{f();}catch(const DataError& e){
        if(e.code()!=code)throw std::runtime_error(std::string("wrong error: ")+e.what());
        return;
    }
    throw std::runtime_error("malformed fixture was accepted");
}
template<class F> void rejects_any(F&& f){
    try{f();}catch(const DataError&){return;}
    throw std::runtime_error("malformed fixture was accepted");
}
void set32(Bytes& b,std::size_t offset,std::uint32_t x){
    check(offset<=b.size() && b.size()-offset>=4,"fixture offset");
    for(unsigned i=0;i<4;++i)b[offset+i]=static_cast<std::uint8_t>(x>>(8u*i));
}
Bytes str(std::string_view s,bool nul=false){Bytes b;put_text(b,s,nul);return b;}
Bytes compressed(std::span<const std::uint8_t> in){
    Bytes bytes;
    put_u32(bytes,static_cast<std::uint32_t>(in.size()));
    const auto limit=compressBound(static_cast<uLong>(in.size()));
    bytes.resize(4+limit);
    uLongf n=limit;
    check(compress2(bytes.data()+4,&n,in.data(),static_cast<uLong>(in.size()),Z_BEST_SPEED)==Z_OK,"zlib fixture encoding");
    bytes.resize(4+n);
    return bytes;
}
Bytes tes4(std::uint32_t flags=0,std::span<const std::uint8_t> additional={}){
    Bytes b,h,p;
    put_u32(h,std::bit_cast<std::uint32_t>(1.7f));put_u32(h,6);put_u32(h,0x801);
    put_subrecord(p,fourcc("HEDR"),h);
    put_bytes(p,additional);put_record(b,fourcc("TES4"),p,0,flags);
    return b;
}
Bytes hexbytes(std::string_view hex){
    auto d=[](char c){if(c>='0'&&c<='9')return c-'0';if(c>='a'&&c<='f')return c-'a'+10;throw std::runtime_error("bad hex");};
    check(hex.size()%2==0,"odd hex");
    Bytes out;
    for(std::size_t i=0;i<hex.size();i+=2) out.push_back(static_cast<std::uint8_t>(16*d(hex[i])+d(hex[i+1])));
    return out;
}
struct Member{std::string name;Bytes stored;bool toggle=false;std::uint64_t hash=0x4567;};
Bytes make_archive(std::uint32_t version,std::string_view folder,std::span<const Member> members,
                   std::uint32_t flags=3) {
    const bool fn=(flags&1u)!=0,nn=(flags&2u)!=0;
    const auto folder_len=fn?static_cast<std::uint32_t>(folder.size()+1):0u;
    std::uint32_t names_len=0;
    if(nn)for(const auto& m:members) names_len+=static_cast<std::uint32_t>(m.name.size()+1);
    const auto block_offset=36u+(version==105?24u:16u);
    std::uint32_t data_offset=block_offset+(fn?1+folder_len:0)+16u*static_cast<std::uint32_t>(members.size())+names_len;
    Bytes b;
    put_text(b,"BSA",true);put_u32(b,version);put_u32(b,36);put_u32(b,flags);
    put_u32(b,1);put_u32(b,static_cast<std::uint32_t>(members.size()));
    put_u32(b,folder_len);put_u32(b,names_len);put_u32(b,0);
    put_u64(b,0x1234);put_u32(b,static_cast<std::uint32_t>(members.size()));
    if(version==105){put_u32(b,0);put_u64(b,block_offset+names_len);}
    else put_u32(b,block_offset+names_len);
    if(fn){put_u8(b,static_cast<std::uint8_t>(folder_len));put_text(b,folder,true);}
    for(const auto& m:members){
        put_u64(b,m.hash);
        put_u32(b,static_cast<std::uint32_t>(m.stored.size())|(m.toggle?0x40000000u:0u));
        put_u32(b,data_offset);
        data_offset+=static_cast<std::uint32_t>(m.stored.size());
    }
    if(nn)for(const auto& m:members)put_text(b,m.name,true);
    for(const auto& m:members)put_bytes(b,m.stored);
    return b;
}
Bytes prefixed(std::string_view name,std::span<const std::uint8_t> contents){
    Bytes b;put_u8(b,static_cast<std::uint8_t>(name.size()));put_text(b,name);put_bytes(b,contents);return b;
}
Bytes lz4_fixture(std::string_view frame,std::uint32_t expected){
    Bytes b;put_u32(b,expected);put_bytes(b,hexbytes(frame));return b;
}

struct Temp {
    std::filesystem::path dir;
    Temp(){
        auto t=std::chrono::steady_clock::now().time_since_epoch().count();
        dir=std::filesystem::temp_directory_path()/("sky_data_test_"+std::to_string(t));
        if(!std::filesystem::create_directory(dir))throw std::runtime_error("could not create fixture directory");
    }
    ~Temp(){std::error_code ec;std::filesystem::remove_all(dir,ec);}
};
#if SKY_TEST_POSIX_FD
struct OwnedFd {
    int value=-1;
    explicit OwnedFd(int fd):value(fd){check(fd>=0,"test descriptor unavailable");}
    ~OwnedFd(){reset();}
    OwnedFd(const OwnedFd&)=delete;
    OwnedFd& operator=(const OwnedFd&)=delete;
    void reset(){if(value>=0){(void)::close(value);value=-1;}}
};
#endif
}

int main(){
    try{
        Temp tmp;
        const auto esp=tmp.dir/"invented.esm",bsa=tmp.dir/"invented.bsa";
        auto plugin=[&](const Bytes& bytes,const Limits& limits=Limits{}){
            write_test_file(esp,bytes);return Plugin::open(esp,limits);
        };
        auto archive=[&](const Bytes& bytes,const Limits& limits=Limits{}){
            write_test_file(bsa,bytes);return BsaArchive::open(bsa,limits);
        };
        test("byte utilities",[]{
            Bytes b{0x78,0x56,0x34,0x12,0xff,0xff,0xff,0xff};
            check(read_u16(b)==0x5678,"u16");
            check(read_u32(b)==0x12345678,"u32");
            check(read_u64(b)==0xffffffff12345678ull,"u64");
            check(read_i32(b,4)==-1,"i32");
            check(fourcc("TES4")==0x34534554u && tag_string(fourcc("LAND"))=="LAND","fourcc");
            rejects([&]{(void)read_u32(b,7);},ErrorCode::truncated);
        });
        test("native probe fixture: TES4 / group / STAT",[&]{
            const auto p=plugin(make_test_plugin());
            check(p.records().size()==2,"record count");
            check(p.groups().size()==1,"group count");
            check(p.header().has_hedr && std::abs(p.header().version-1.7)<1e-5,"HEDR");
            check(p.header().master() && !p.header().light(),"header flags");
            check(p.records()[1].type==fourcc("STAT") && p.records()[1].parent_group==0,"record parent");
            check(p.records()[1].form_version==44 && p.records()[1].raw_object_id()==0x800,"form metadata");
            const auto payload=p.read_record(1);
            const auto* edid=payload.find(fourcc("EDID"));
            check(edid!=nullptr,"EDID");
            const auto name=payload.view(*edid);
            check(name.size()==18 && std::string_view(reinterpret_cast<const char*>(name.data()),name.size()-1)=="NativeProbeStatic","EDID content");
        });
        test("TES4 master order / localized and light flags",[&]{
            Bytes add;put_subrecord(add,fourcc("MAST"),str("First.esm",true));
            put_subrecord(add,fourcc("DATA"),Bytes(8,0));
            put_subrecord(add,fourcc("MAST"),str("Second.esl",true));
            const auto p=plugin(tes4(0x281u,add));
            check(p.header().localized()&&p.header().light()&&p.header().master(),"flag metadata");
            check(p.header().masters==std::vector<std::string>{"First.esm","Second.esl"},"master order");
        });
        test("preorder nested groups and raw form IDs",[&]{
            auto b=tes4();Bytes innermost,sub,inner,outer;
            put_subrecord(sub,fourcc("EDID"),str("InventedCell",true));
            put_record(innermost,fourcc("CELL"),sub,0x1200abcdu);
            put_group(inner,0x345u,6,innermost);
            put_group(outer,0x123u,1,inner);
            put_group(b,fourcc("WRLD"),0,outer);
            const auto p=plugin(b);
            check(p.groups().size()==3,"nested count");
            check(p.groups()[0].parent_group==no_group&&p.groups()[1].parent_group==0&&p.groups()[2].parent_group==1,"group preorder");
            check(p.groups()[1].label==0x123u&&p.groups()[2].type==6,"group labels");
            check(p.records()[1].parent_group==2 && p.records()[1].form_id==0x1200abcdu,"record ancestry");
            check(p.records()[1].payload_offset==p.records()[1].offset+24,"record offsets");
        });
        test("zlib compressed record and XXXX 70000-byte field",[&]{
            auto b=tes4();Bytes payload,ext;
            put_u32(payload,fourcc("XXXX"));put_u16(payload,4);put_u32(payload,70000);
            put_u32(payload,fourcc("DATA"));put_u16(payload,0x1170); // short length deliberately ignored
            Bytes expected(70000);
            for(std::size_t i=0;i<expected.size();++i)expected[i]=static_cast<std::uint8_t>(i%251);
            put_bytes(payload,expected);
            put_subrecord(payload,fourcc("EDID"),str("Tail",true));
            put_record(b,fourcc("STAT"),compressed(payload),0x800,compressed_record);
            const auto p=plugin(b);check(p.records()[1].compressed(),"compressed flag");
            const auto decoded=p.read_record(1);
            check(decoded.fields.size()==2&&decoded.fields[0].size==70000&&decoded.fields[0].type==fourcc("DATA"),"XXXX");
            check(std::equal(expected.begin(),expected.end(),decoded.view(decoded.fields[0]).begin()),"zlib exact bytes");
            check(decoded.find(fourcc("EDID"))!=nullptr,"tail field survives XXXX");
        });
        test("truncated plugin header and record",[&]{
            auto b=make_test_plugin();b.resize(23);
            rejects([&]{plugin(b);},ErrorCode::truncated);
            b=make_test_plugin();b.pop_back();
            rejects([&]{plugin(b);},ErrorCode::truncated);
        });
        test("invalid group sizes / nested overrun",[&]{
            auto b=tes4();Bytes sub;put_record(sub,fourcc("STAT"),Bytes{1,2,3});
            auto offset=b.size();put_group(b,fourcc("STAT"),0,sub);
            set32(b,offset+4,23);
            rejects([&]{plugin(b);},ErrorCode::malformed);
            b=tes4();offset=b.size();put_group(b,fourcc("STAT"),0,sub);
            set32(b,offset+4,24+24+1);
            rejects([&]{plugin(b);},ErrorCode::truncated);
        });
        test("record and group caps / metadata budget",[&]{
            auto b=make_test_plugin();
            Limits l;l.max_records=1;
            rejects([&]{plugin(b,l);},ErrorCode::limit);
            l=Limits{};l.max_groups=0;
            rejects([&]{plugin(b,l);},ErrorCode::limit);
            l=Limits{};l.max_depth=0;
            rejects([&]{plugin(b,l);},ErrorCode::limit);
            l=Limits{};l.max_metadata_bytes=1;
            rejects([&]{plugin(b,l);},ErrorCode::limit);
        });
        test("dangling / nested / oversized subrecord controls",[&]{
            Bytes payload;put_u32(payload,fourcc("XXXX"));put_u16(payload,4);put_u32(payload,123);
            auto b=tes4();put_record(b,fourcc("STAT"),payload,0x800);
            auto p=plugin(b);
            rejects([&]{(void)p.read_record(1);},ErrorCode::truncated);
            put_u32(payload,fourcc("XXXX"));put_u16(payload,4);
            b=tes4();put_record(b,fourcc("STAT"),payload,0x800);p=plugin(b);
            rejects([&]{(void)p.read_record(1);},ErrorCode::malformed);
            payload.clear();put_u32(payload,fourcc("DATA"));put_u16(payload,99);
            b=tes4();put_record(b,fourcc("STAT"),payload,0x800);p=plugin(b);
            rejects([&]{(void)p.read_record(1);},ErrorCode::truncated);
        });
        test("zlib oversized output / trailing data rejected",[&]{
            Bytes payload;put_subrecord(payload,fourcc("EDID"),str("Small",true));
            auto z=compressed(payload);set32(z,0,0x7fffffffu);
            auto b=tes4();put_record(b,fourcc("STAT"),z,0x800,compressed_record);
            auto p=plugin(b);rejects([&]{(void)p.read_record(1);},ErrorCode::limit);
            z=compressed(payload);z.push_back(0);
            b=tes4();put_record(b,fourcc("STAT"),z,0x800,compressed_record);
            p=plugin(b);rejects([&]{(void)p.read_record(1);},ErrorCode::malformed);
        });
        test("master path traversal and stale plugin index",[&]{
            Bytes add;put_subrecord(add,fourcc("MAST"),str("../x.esm",true));
            rejects([&]{plugin(tes4(0,add));},ErrorCode::malformed);
            auto b=make_test_plugin();
            auto p=plugin(b);
            b.resize(b.size()-1);write_test_file(esp,b);
            rejects([&]{(void)p.read_record(1);},ErrorCode::changed);
        });
        test("BSA v103/v104/v105 probe fixtures and case insensitive lookup",[&]{
            for(auto version:{103u,104u,105u}){
                const auto a=archive(make_test_bsa(version));
                check(a.header().version==version&&a.entries().size()==1,"BSA header/entries");
                check(!a.header().noncanonical_folder_offsets,"canonical BSA offset");
                check(a.entries()[0].path=="test/probe.txt","archive path");
                check(a.find("TEST\\Probe.TXT")==0,"normalized lookup");
                check(a.read("test/probe.txt")==str("Native archive probe\n"),"archive content");
                check(!a.find("test/absent.txt"),"missing lookup");
                rejects([&]{(void)a.read("test/absent.txt");},ErrorCode::missing);
            }
        });
        test("multi-folder BSA103/104/105 fixture, roundtrip, metadata and stable ordering",[&]{
            // Opaque invented sample bytes. NIF/DDS parsing is tested by the asset
            // module; here we test the package framing and exact payloads only.
            std::vector<ArchiveFile> files{
                {"Textures\\Technical.DDS",Bytes{0x44,0x44,0x53,0x20,0xff,0,1}},
                {"meshes/Foo/Sample.NIF",Bytes{0x4e,0x49,0x46,0,3,4,0xff}},
                {"meshes/foo/Second.nif",Bytes{1,2,3,4,5,6}},
                {"meshes/root-test.nif",Bytes{9,8,7}},
                {"Root.txt",str("root member")},
                {"textures/empty.bin",{}}};
            for(auto version:{103u,104u,105u}){
                const auto b=make_test_archive(files,version);
                auto reverse=files;std::reverse(reverse.begin(),reverse.end());
                check(b==make_test_archive(reverse,version),"deterministic archive bytes");
                const auto a=archive(b);
                const auto& h=a.header();
                check(h.version==version&&h.flags==3&&h.folder_count==4&&h.file_count==6,"multi-file header");
                check(!h.noncanonical_folder_offsets&&(h.content_flags&3u)==3u,"folder offsets/content flags");
                for(const auto& f:files){
                    const auto i=a.find(f.path);
                    check(i.has_value(),"multi-folder path missing");
                    check(a.entries()[*i].path==normalize_asset_path(f.path),"canonical path");
                    check(!a.entries()[*i].compressed&&a.read(*i)==f.bytes,"multi-folder payload roundtrip");
                }
                const auto& known=a.entries()[*a.find("meshes/foo/sample.nif")];
                check(known.folder_hash==0xa113c9f26d0a6f6full&&known.file_hash==0xc2fe41217306ec65ull,"NIF standard hashes");
                const auto& root=a.entries()[*a.find("root.txt")];
                check(root.folder_hash==0,"root folder hash");
                std::uint64_t cursor=36ull+(version==105?24ull:16ull)*h.folder_count+h.folder_count+
                                     h.folder_names_length+16ull*h.file_count+h.file_names_length;
                for(const auto& entry:a.entries()){
                    check(entry.data_offset==cursor,"contiguous sorted file offsets");
                    cursor+=entry.stored_size;
                }
                check(cursor==b.size(),"last payload ends at EOF");
                const auto empty=archive(make_test_archive({},version));
                check(empty.entries().empty()&&empty.header().folder_count==0,"empty named archive");
            }
        });
        test("multi-folder fixture bounds and invalid input",[&]{
            const std::string folder(254,'x'),stem(255,'y');
            const std::vector<ArchiveFile> longest{{folder+"/"+stem+".nif",{11,22}}};
            auto a=archive(make_test_archive(longest,105));
            check(a.read(longest[0].path)==longest[0].bytes,"maximal valid folder/stem");
            for(const auto& path:{std::string("../x"),std::string("d:/x"),std::string("a//b"),std::string("/.foo"),std::string("a/.foo")})
                rejects([&]{(void)make_test_archive({{path,{}}});},ErrorCode::malformed);
            rejects([&]{(void)make_test_archive({{"MESHES/A.NIF",{}},{"meshes\\a.nif",{}}});},ErrorCode::malformed);
            rejects([&]{(void)make_test_archive({{std::string(255,'x')+"/a",{}}});},ErrorCode::limit);
            rejects([&]{(void)make_test_archive({{std::string(256,'x')+".nif",{}}});},ErrorCode::limit);
            rejects([&]{(void)make_test_archive({},102);},ErrorCode::unsupported);
            const std::vector<ArchiveFile> two{{"a/a.nif",{1,2}},{"b/a.dds",{3}}};
            Limits l;l.max_archive_folders=1;
            rejects([&]{(void)make_test_archive(two,104,l);},ErrorCode::limit);
            l=Limits{};l.max_archive_entries=1;
            rejects([&]{(void)make_test_archive(two,104,l);},ErrorCode::limit);
            l=Limits{};l.max_name_bytes=3;
            rejects([&]{(void)make_test_archive(two,104,l);},ErrorCode::limit);
            l=Limits{};l.max_entry_bytes=1;
            rejects([&]{(void)make_test_archive(two,104,l);},ErrorCode::limit);
            l=Limits{};l.max_file_size=36;
            rejects([&]{(void)make_test_archive(two,104,l);},ErrorCode::limit);
            l=Limits{};l.max_metadata_bytes=10;
            rejects([&]{(void)make_test_archive(two,104,l);},ErrorCode::limit);
        });
        test("multi-folder fixture rejects shortened metadata and data overlap",[&]{
            auto b=make_test_archive({{"meshes/a.nif",{1,2,3}},{"textures/b.dds",{4,5,6}}},105);
            auto shortened=b;shortened.pop_back();
            rejects([&]{(void)archive(shortened);},ErrorCode::truncated);
            // First folder offset in v105 is advisory; the actual file record lies
            // after both folder records and the length-prefixed first folder name.
            const std::size_t first=36+2*24+1+b[36+2*24];
            set32(b,first+12,1);
            rejects([&]{(void)archive(b);},ErrorCode::malformed);
        });
#if SKY_TEST_POSIX_FD
        test("seekable plugin FD: unchanged cursor, shared ownership and no pathname reopen",[&]{
            write_test_file(esp,make_test_plugin());
            OwnedFd fd(::open(esp.c_str(),O_RDONLY));
            check(::lseek(fd.value,17,SEEK_SET)==17,"set borrowed fd offset");
            const auto p=Plugin::open_fd(fd.value,"SafSelected.esm");
            check(p.path()=="SafSelected.esm"&&p.records().size()==2&&p.groups().size()==1,"FD plugin index");
            check(::lseek(fd.value,0,SEEK_CUR)==17,"indexing did not move borrowed cursor");
            check(p.read_record(1).find(fourcc("EDID"))!=nullptr,"FD lazy record");
            check(::lseek(fd.value,0,SEEK_CUR)==17,"lazy read did not move borrowed cursor");
            auto copy=p;
            fd.reset();
            check(std::filesystem::remove(esp),"unlink original synthetic file");
            check(copy.read_record(1).find(fourcc("EDID"))!=nullptr,"duplicate still reads without original descriptor/path");
        });
        test("seekable BSA FD: original closed, retained copies and stale length",[&]{
            write_test_file(bsa,make_test_archive({{"meshes/a.nif",{1,2,3}},{"textures/b.dds",{4,5,6}}},105));
            OwnedFd fd(::open(bsa.c_str(),O_RDONLY));
            check(::lseek(fd.value,3,SEEK_SET)==3,"set BSA borrowed cursor");
            auto a=BsaArchive::open_fd(fd.value,"Selected.bsa");
            auto copy=a;
            check(a.path()=="Selected.bsa"&&a.header().version==105&&a.read("meshes/a.nif")==Bytes({1,2,3}),"FD archive reads");
            check(::lseek(fd.value,0,SEEK_CUR)==3,"BSA reads did not change offset");
            fd.reset();
            check(copy.read("textures/b.dds")==Bytes({4,5,6}),"BSA duplicate retained");
            OwnedFd mutator(::open(bsa.c_str(),O_WRONLY));
            check(::ftruncate(mutator.value,36)==0,"truncate synthetic backing file");
            rejects([&]{(void)a.read(0);},ErrorCode::changed);
        });
        test("FD bounds and non-readable/non-regular refusal",[&]{
            write_test_file(esp,make_test_plugin());
            OwnedFd fd(::open(esp.c_str(),O_RDONLY));
            rejects([&]{(void)Plugin::open_fd(-1,"A.esm");},ErrorCode::io);
            rejects([&]{(void)Plugin::open_fd(fd.value,"../A.esm");},ErrorCode::malformed);
            rejects([&]{(void)BsaArchive::open_fd(fd.value,"/A.bsa");},ErrorCode::malformed);
            Limits l;l.max_file_size=5;
            rejects([&]{(void)Plugin::open_fd(fd.value,"A.esm",l);},ErrorCode::limit);
            OwnedFd write_only(::open(esp.c_str(),O_WRONLY));
            rejects([&]{(void)Plugin::open_fd(write_only.value,"A.esm");},ErrorCode::io);
            int pipefd[2]{};check(::pipe(pipefd)==0,"create synthetic pipe");
            OwnedFd reader(pipefd[0]),writer(pipefd[1]);
            rejects([&]{(void)Plugin::open_fd(reader.value,"Pipe.esm");},ErrorCode::io);
            rejects([&]{(void)BsaArchive::open_fd(reader.value,"Pipe.bsa");},ErrorCode::io);
            OwnedFd directory(::open(tmp.dir.c_str(),O_RDONLY));
            rejects([&]{(void)Plugin::open_fd(directory.value,"Directory.esm");},ErrorCode::io);
        });
#endif
        test("BSA 104 zlib / embedded name / compression toggle XOR",[&]{
            const auto data=str("Original invented archive contents.");
            std::vector<Member> members{
                {"First.bin",prefixed("Data\\First.bin",compressed(data)),false,0x111},
                {"Plain.bin",prefixed("Data\\Plain.bin",str("raw")),true,0x222}};
            const auto a=archive(make_archive(104,"Data",members,0x107u));
            check(a.header().compressed_by_default() && a.header().embedded_names(),"archive flags");
            check(a.entries()[0].compressed&&!a.entries()[1].compressed,"per-entry xor");
            check(a.read("data/first.bin")==data,"zlib BSA");
            check(a.read("data/plain.bin")==str("raw"),"raw BSA");
        });
        test("Oblivion BSA103 zlib, compression toggle and obsolete embedded-name flag",[&]{
            const auto payload=str("Invented Oblivion resource bytes. None are game assets.");
            const std::vector<Member> members{
                {"First.nif",compressed(payload),false,0x111},
                {"Plain.dds",str("uncompressed"),true,0x222},
                {"Empty.bin",compressed(Bytes{}),false,0x333}};
            // Version 103 never serializes an embedded filename prefix; a
            // wrongly set bit from a packer is retained as raw metadata only.
            const auto a=archive(make_archive(103,"Data\\Mesh",members,0x107));
            check(a.header().version==103&&a.header().flags==0x107&&a.header().compressed_by_default()&&!a.header().embedded_names(),"v103 flags");
            check(a.entries()[0].compressed&&!a.entries()[1].compressed,"v103 compression toggle");
            check(a.read("data/mesh/first.nif")==payload,"v103 zlib");
            check(a.read("data/mesh/plain.dds")==str("uncompressed"),"v103 raw");
            check(a.read("data/mesh/empty.bin").empty(),"v103 compressed empty file");
            // Standard hash-only layout without folder or file names.
            std::vector<Member> hash{{"sample.nif",payload,false,0xc2fe41217306ec65ull}};
            auto b=make_archive(103,"",hash,0);
            set32(b,36,0x6d0a6f6fu);set32(b,40,0xa113c9f2u);
            auto unnamed=archive(b);
            check(unnamed.entries()[0].path.empty()&&unnamed.read("meshes/foo/sample.nif")==payload,"v103 hash-only read");
        });
        // Reference frames generated from invented bytes by liblz4 1.10.0 with
        // content-size, block-checksum and content-checksum flags enabled.
        constexpr std::string_view compressed_frame=
            "04224d187c400007000000000000f52d000000ff0d426f756e6465642073796e746865746963204c5a34206461746121201c00ffffffffffffd25061746121203018b0c300000000485d0e25";
        constexpr std::string_view raw_frame=
            "04224d187c401100000000000000c511000080000102030405060708090a0b0c0d0e0f10c2ad777c00000000c2ad777c";
        constexpr std::string_view empty_frame="04224d187440bd00000000055dcc02";
        test("BSA 105 real reference LZ4 frames, compressed/raw/empty",[&]{
            Bytes expected;
            for(int i=0;i<64;++i)put_text(expected,"Bounded synthetic LZ4 data! ");
            Bytes raw_data(17);for(unsigned i=0;i<17;++i)raw_data[i]=static_cast<std::uint8_t>(i);
            std::vector<Member> members{
                {"Compressed.bin",lz4_fixture(compressed_frame,1792),true,1},
                {"Raw.bin",lz4_fixture(raw_frame,17),true,2},
                {"Empty.bin",lz4_fixture(empty_frame,0),true,3}};
            const auto a=archive(make_archive(105,"Data",members));
            check(a.read("data/compressed.bin")==expected,"LZ4 overlap decode");
            check(a.read("data/raw.bin")==raw_data,"LZ4 raw block");
            check(a.read("data/empty.bin").empty(),"LZ4 empty frame");
        });
        test("BSA 105 linked multi-block LZ4 reference frame",[&]{
            constexpr std::string_view linked=
                "04224d185c40b0300100000000009459010000ff3f4c696e6b65642d6672616d6520636f6e74656e7420666f722063726f73"
                "732d626c6f636b20686973746f72792e20000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f4e"
                "00ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"
                "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"
                "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"
                "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"
                "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"
                "ffffffffffffff9a506520636f6e95c2f7cb3a0000000ff0ffffffffffffffffffffffffffffffffffffffffffffffffffff"
                "ffffffffffffffffffffffffffffffffffffffffffffffc8501b1c1d1e1f36c36d49000000005a01a889";
            Bytes expected;
            for(int i=0;i<1000;++i){
                put_text(expected,"Linked-frame content for cross-block history. ");
                for(unsigned j=0;j<32;++j)expected.push_back(static_cast<std::uint8_t>(j));
            }
            std::vector<Member> m{{"Linked.bin",lz4_fixture(linked,78000),true}};
            auto a=archive(make_archive(105,"Data",m));
            check(a.read(0)==expected,"cross-block history");
        });
        test("BSA 105 LZ4 checksum and declared-size errors",[&]{
            auto bytes=lz4_fixture(compressed_frame,1792);bytes.back()^=1;
            std::vector<Member> m{{"Broken.bin",bytes,true}};
            auto a=archive(make_archive(105,"Data",m));
            rejects([&]{(void)a.read(0);},ErrorCode::malformed);
            m[0].stored=lz4_fixture(compressed_frame,10);
            a=archive(make_archive(105,"Data",m));
            rejects([&]{(void)a.read(0);},ErrorCode::malformed);
        });
        test("BSA counts / invalid names / overlapping data",[&]{
            auto b=make_test_bsa(105);set32(b,20,2);
            rejects_any([&]{archive(b);});
            b=make_test_bsa();set32(b,52+1+5+12,1);
            rejects([&]{archive(b);},ErrorCode::malformed);
            std::vector<Member> m{{"../bad",str("raw")}};
            rejects([&]{archive(make_archive(104,"Data",m));},ErrorCode::malformed);
            m={{"bad",str("raw")}};
            rejects([&]{archive(make_archive(104,"../Data",m));},ErrorCode::malformed);
            m={{"A.bin",str("one"),false,1},{"a.BIN",str("two"),false,2}};
            rejects([&]{archive(make_archive(104,"Data",m));},ErrorCode::malformed);
        });
        test("BSA path normalization and embedded traversal",[&]{
            for(const auto* path:{"","/a","\\a","a/../b","c:\\a","a//b","a/","a/.","a. ","a/./b","a:b"})
                rejects([&]{(void)normalize_asset_path(path);},ErrorCode::malformed);
            check(normalize_asset_path("MeShEs\\Test.NIF")=="meshes/test.nif","case normalization");
            std::vector<Member> m{{"Good",prefixed("../bad",str("raw"))}};
            const auto a=archive(make_archive(104,"Data",m,0x103));
            rejects([&]{(void)a.read(0);},ErrorCode::malformed);
        });
        test("BSA no names metadata and indexed read / zero length member",[&]{
            std::vector<Member> m{{"A.bin",str("invented"),false,1},{"B.bin",{},false,2}};
            const auto a=archive(make_archive(104,"",m,0));
            check(a.entries().size()==2 && a.entries()[0].file_hash==1,"unnamed archive metadata");
            check(a.entries()[0].path.empty()&&!a.find("a.bin"),"no invented names");
            check(a.read(0)==str("invented")&&a.read(1).empty(),"indexed unnamed read");
        });
        test("BSA hash-only relative lookup and collision refusal",[&]{
            // The constants below were calculated independently from the public
            // BSA hash description for invented paths meshes/foo + sample.nif.
            std::vector<Member> m{{"sample.nif",str("hashed synthetic NIF placeholder"),false,0xc2fe41217306ec65ull}};
            auto b=make_archive(105,"",m,0);
            set32(b,36,0x6d0a6f6fu);set32(b,40,0xa113c9f2u);
            auto a=archive(b);
            check(a.entries()[0].path.empty(),"metadata does not invent a filename");
            check(a.find("MESHES\\foo/sample.NIF")==0,"hash-only normalization and lookup");
            check(a.read("meshes/foo/sample.nif")==m[0].stored,"hash-only payload");
            m.push_back(m[0]);b=make_archive(105,"",m,0);
            set32(b,36,0x6d0a6f6fu);set32(b,40,0xa113c9f2u);a=archive(b);
            rejects([&]{(void)a.find("meshes/foo/sample.nif");},ErrorCode::malformed);
        });
        test("BSA metadata and per-entry budgets / stale file",[&]{
            auto b=make_test_bsa();
            Limits l;l.max_archive_entries=0;
            rejects([&]{archive(b,l);},ErrorCode::limit);
            l=Limits{};l.max_entry_bytes=3;
            auto a=archive(b,l);
            rejects([&]{(void)a.read(0);},ErrorCode::limit);
            a=archive(b);b.pop_back();write_test_file(bsa,b);
            rejects([&]{(void)a.read(0);},ErrorCode::changed);
        });
        test("bounded synthetic prefix and mutation robustness",[&]{
            auto valid=make_test_plugin();
            for(std::size_t n=0;n<valid.size();++n){
                Bytes prefix(valid.begin(),valid.begin()+static_cast<std::ptrdiff_t>(n));
                // A prefix ending exactly after TES4 alone is also a valid plugin.
                try{
                    const auto p=plugin(prefix);
                    for(std::size_t i=0;i<p.records().size();++i)(void)p.read_record(i);
                }catch(const DataError&){}
            }
            auto arc=make_test_bsa(105);
            for(std::size_t n=0;n<arc.size();++n){
                Bytes prefix(arc.begin(),arc.begin()+static_cast<std::ptrdiff_t>(n));
                rejects_any([&]{archive(prefix);});
            }
            Limits l;l.max_records=128;l.max_groups=32;l.max_archive_entries=128;
            l.max_record_bytes=4096;l.max_entry_bytes=4096;l.max_metadata_bytes=65536;
            for(std::size_t i=0;i<valid.size();++i){
                auto mutant=valid;mutant[i]^=0xa5;
                try{
                    auto p=plugin(mutant,l);
                    for(std::size_t j=0;j<p.records().size();++j)(void)p.read_record(j);
                }catch(const DataError&){}
            }
            for(std::size_t i=0;i<arc.size();++i){
                auto mutant=arc;mutant[i]^=0xa5;
                try{
                    auto a=archive(mutant,l);
                    for(std::size_t j=0;j<a.entries().size();++j)(void)a.read(j);
                }catch(const DataError&){}
            }
        });
        std::cout<<tests<<" data tests passed (all generated/synthetic)\n";
        return 0;
    } catch(const std::exception& e){std::cerr<<"FAIL "<<e.what()<<'\n';return 1;}
}
