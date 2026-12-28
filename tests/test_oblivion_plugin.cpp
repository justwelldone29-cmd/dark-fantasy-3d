#include "sky/data.hpp"
#include "sky/data_fixture.hpp"
#include <algorithm>
#include <bit>
#include <chrono>
#include <cstdint>
#include <filesystem>
#include <iostream>
#include <stdexcept>
#include <vector>
#include <zlib.h>
#if defined(__unix__) || defined(__ANDROID__) || defined(__APPLE__)
#include <fcntl.h>
#include <unistd.h>
#endif

using namespace sky::data;
using namespace sky::data::fixtures;
namespace {
int checks=0;
void check(bool value,const char* why){++checks;if(!value)throw std::runtime_error(why);}
template<class F> void reject(F&& f,ErrorCode code,const char* name){
    try{f();}catch(const DataError& e){check(e.code()==code,name);return;}check(false,name);
}
template<class F> void reject_any(F&& f,const char* name){try{f();}catch(const DataError&){check(true,name);return;}check(false,name);}
// Independent classic wire framing: data size excludes the record header;
// group size includes its complete header, with no trailing form version.
void record4(Bytes& out,std::uint32_t type,const Bytes& payload,std::uint32_t id=0,
             std::uint32_t flags=0,std::uint32_t revision=0x12345678){
    put_u32(out,type);put_u32(out,static_cast<std::uint32_t>(payload.size()));
    put_u32(out,flags);put_u32(out,id);put_u32(out,revision);put_bytes(out,payload);
}
void group4(Bytes& out,std::uint32_t label,std::int32_t type,const Bytes& body){
    put_u32(out,fourcc("GRUP"));put_u32(out,static_cast<std::uint32_t>(20+body.size()));
    put_u32(out,label);put_u32(out,std::bit_cast<std::uint32_t>(type));put_u32(out,0xaabb0099);put_bytes(out,body);
}
void edit32(Bytes& b,std::size_t p,std::uint32_t v){for(int i=0;i<4;++i)b.at(p+i)=static_cast<std::uint8_t>(v>>(8*i));}
Bytes zstr(std::string_view s){Bytes x;put_text(x,s,true);return x;}
Bytes header4(float version=1.0f,std::uint32_t flags=1,const Bytes& extra={}){
    Bytes out,body,hedr;
    put_u32(hedr,std::bit_cast<std::uint32_t>(version));put_u32(hedr,5);put_u32(hedr,0x810);
    put_subrecord(body,fourcc("HEDR"),hedr);put_bytes(body,extra);
    record4(out,fourcc("TES4"),body,0,flags);return out;
}
Bytes compressed(const Bytes& data){
    Bytes out;put_u32(out,static_cast<std::uint32_t>(data.size()));
    auto size=compressBound(static_cast<uLong>(data.size()));out.resize(4+size);
    check(compress2(out.data()+4,&size,data.data(),data.size(),Z_BEST_SPEED)==Z_OK,"fixture compress");
    out.resize(4+size);return out;
}
struct FixtureDirectory{
    std::filesystem::path dir;
    FixtureDirectory(){dir=std::filesystem::temp_directory_path()/
        ("tes4-oblivion-plugin-test-"+std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
        std::filesystem::create_directories(dir);}
    ~FixtureDirectory(){std::error_code ec;std::filesystem::remove_all(dir,ec);}
};
}
int main(){
 try{
    FixtureDirectory tmp;
    const auto path=tmp.dir/"Protocol.esm";
    auto open=[&](const Bytes& b,const Limits& l=Limits{}){write_test_file(path,b);return Plugin::open(path,l);};
    auto header=header4();auto p=open(header);
    check(p.header().format==PluginFormat::Oblivion&&p.header().header_size()==20&&p.header().version==1.0f,"classic 20-byte TES4 detected");
    check(p.header().has_hedr&&p.header().declared_record_count==5&&p.header().next_object_id==0x810&&p.header().master(),"classic HEDR fields");
    check(p.records().size()==1&&p.records()[0].payload_offset==20&&p.records()[0].version_control==0x12345678&&
        p.records()[0].form_version==0&&p.records()[0].unknown==0,"classic header metadata and absent form version");
    check(p.read_record(0).fields.size()==1&&p.read_record(0).fields[0].size==12,"classic lazy header subrecord");
    p=open(header4(.8f,0x281));
    check(p.header().version==.8f&&p.header().master()&&!p.header().light()&&!p.header().localized(),"classic .8 framing and no Skyrim-only flags");
    Bytes extras;put_subrecord(extras,fourcc("MAST"),zstr("ProtocolMaster.esm"));put_subrecord(extras,fourcc("DATA"),Bytes(8,0));
    p=open(header4(1,1,extras));check(p.header().masters==std::vector<std::string>{"ProtocolMaster.esm"},"classic ordered MAST");
    Bytes file=header4(),raw,leaf,inner,outer;
    put_subrecord(raw,fourcc("EDID"),zstr("ProtocolStatic"));record4(leaf,fourcc("STAT"),raw,0x12000345,0x20);
    group4(inner,0x900,6,leaf);group4(outer,0x800,1,inner);group4(file,fourcc("WRLD"),0,outer);
    p=open(file);
    check(p.groups().size()==3&&p.groups()[0].parent_group==no_group&&p.groups()[1].parent_group==0&&p.groups()[2].parent_group==1,"classic nested GRUP ancestry");
    check(p.groups()[0].version_control==0xaabb0099&&p.groups()[0].unknown==0&&p.groups()[2].size==20+leaf.size(),"classic GRUP includes 20-byte header");
    check(p.records()[1].parent_group==2&&p.records()[1].payload_offset==p.records()[1].offset+20&&p.records()[1].deleted()&&
        p.records()[1].raw_plugin_index()==0x12&&p.records()[1].raw_object_id()==0x345,"classic record metadata/form ID");
    const auto payload=p.read_record(1);const auto* edid=payload.find(fourcc("EDID"));
    check(edid&&std::ranges::equal(payload.view(*edid),zstr("ProtocolStatic")),"classic lazy payload exact");
    auto dataz=header4();Bytes extended;
    put_u32(extended,fourcc("XXXX"));put_u16(extended,4);put_u32(extended,70000);
    put_u32(extended,fourcc("DATA"));put_u16(extended,0);put_bytes(extended,Bytes(70000,0x89));
    record4(dataz,fourcc("STAT"),compressed(extended),0x810,compressed_record);
    p=open(dataz);const auto decode=p.read_record(1);
    check(decode.fields.size()==1&&decode.fields[0].size==70000&&decode.view(decode.fields[0])[69999]==0x89,"classic bounded zlib and extended subrecord");
    p=open(make_test_plugin());check(p.header().format==PluginFormat::SkyrimFamily&&p.header().header_size()==24&&p.records()[0].form_version==44,"24-byte framing remains compatible");
    for(std::size_t n=0;n<header.size();++n)
        reject_any([&]{(void)open(Bytes(header.begin(),header.begin()+static_cast<std::ptrdiff_t>(n)));},"classic truncated header rejected");
    auto bad=header;edit32(bad,0,fourcc("TES3"));reject([&]{(void)open(bad);},ErrorCode::unsupported,"wrong plugin magic");
    bad=header;edit32(bad,24,fourcc("HEDR"));reject([&]{(void)open(bad);},ErrorCode::malformed,"ambiguous header signature");
    bad=header;edit32(bad,20,fourcc("DATA"));reject([&]{(void)open(bad);},ErrorCode::malformed,"missing HEDR signature");
    bad=header;edit32(bad,8,compressed_record);reject([&]{(void)open(bad);},ErrorCode::unsupported,"compressed header not guessed");
    bad=file;edit32(bad,header.size()+4,19);reject([&]{(void)open(bad);},ErrorCode::malformed,"GRUP shorter than header");
    bad=file;edit32(bad,header.size()+4,0xffffffff);reject([&]{(void)open(bad);},ErrorCode::truncated,"GRUP beyond file extent");
    bad=file;bad.pop_back();reject([&]{(void)open(bad);},ErrorCode::truncated,"classic group payload truncated");
    Limits l;l.max_records=1;reject([&]{(void)open(file,l);},ErrorCode::limit,"record cap classic");
    l=Limits{};l.max_groups=2;reject([&]{(void)open(file,l);},ErrorCode::limit,"group cap classic");
    l=Limits{};l.max_depth=2;reject([&]{(void)open(file,l);},ErrorCode::limit,"nesting cap classic");
    l=Limits{};l.max_record_bytes=11;reject([&]{(void)open(file,l);},ErrorCode::limit,"payload cap classic");
    p=open(file);bad=file;edit32(bad,p.records()[1].offset+16,0x11);write_test_file(path,bad);
    reject([&]{(void)p.read_record(1);},ErrorCode::changed,"lazy classic header change detected");
#if defined(__unix__) || defined(__ANDROID__) || defined(__APPLE__)
    write_test_file(path,file);int fd=::open(path.c_str(),O_RDONLY);check(fd>=0,"descriptor fixture opened");
    auto descriptor_plugin=Plugin::open_fd(fd,"Protocol.esm");::close(fd);
    check(descriptor_plugin.header().header_size()==20&&descriptor_plugin.read_record(1).fields.size()==1,"descriptor classic parser retains duplicate");
#endif
    std::cout<<"Oblivion plugin: "<<checks<<" checks passed (20-byte classic and regression 24-byte, synthetic only)\n";
    return 0;
 }catch(const std::exception& e){std::cerr<<"Oblivion plugin test failure after "<<checks<<" checks: "<<e.what()<<'\n';return 1;}
}
