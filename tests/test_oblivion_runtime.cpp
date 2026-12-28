#include "sky/runtime.hpp"
#include "sky/data.hpp"
#include "sky/data_fixture.hpp"
#include <bit>
#include <chrono>
#include <cstdint>
#include <filesystem>
#include <iostream>
#include <stdexcept>
#include <string_view>
#include <zlib.h>

using namespace sky::data;
using namespace sky::data::fixtures;
using namespace sky::runtime;
namespace {
int checks=0;
void check(bool yes,const char* why){++checks;if(!yes)throw std::runtime_error(why);}
template<class F> void reject(F&& f,ParseIssue issue,const char* why){
    try{f();}catch(const ParseError& e){check(e.issue==issue,why);return;}check(false,why);
}
template<class F> void reject_any(F&& f,const char* why){try{f();}catch(const ParseError&){check(true,why);return;}check(false,why);}
using ByteVec=std::vector<std::uint8_t>;
Bytes text(std::string_view s,bool nul=true){Bytes b;put_text(b,s,nul);return b;}
Bytes u32(std::uint32_t x){Bytes b;put_u32(b,x);return b;}
void set32(Bytes& b,std::size_t p,std::uint32_t x){for(unsigned i=0;i<4;++i)b.at(p+i)=static_cast<std::uint8_t>(x>>(8*i));}
void field(RecordPayload& p,std::uint32_t type,const Bytes& v){
    p.fields.push_back({type,static_cast<std::uint32_t>(p.bytes.size()),static_cast<std::uint32_t>(v.size())});
    put_bytes(p.bytes,v);
}
Bytes schr(std::uint32_t refs=2,std::uint32_t code=4,std::uint32_t variable_field=5,std::uint32_t type=0x100){
    Bytes b;put_u32(b,0x77553311);put_u32(b,refs);put_u32(b,code);put_u32(b,variable_field);put_u32(b,type);return b;
}
Bytes slsd(std::uint32_t index,std::uint32_t raw_flags){
    Bytes b;put_u32(b,index);put_bytes(b,Bytes(12,0));put_u32(b,raw_flags);put_u32(b,0);return b;
}
RecordPayload script_payload(){
    RecordPayload p;
    field(p,fourcc("EDID"),text("TechnicalScript"));field(p,fourcc("SCHR"),schr());
    field(p,fourcc("SCDA"),Bytes{0xa1,0xb2,0xc3,0xd4}); // uninterpreted invented bytes, not real script opcodes
    field(p,fourcc("SCTX"),text("technical metadata fixture",false));
    field(p,fourcc("SLSD"),slsd(1,1));field(p,fourcc("SCVR"),text("ProbeA"));
    field(p,fourcc("SLSD"),slsd(5,0xaabb0000));field(p,fourcc("SCVR"),text("ProbeB"));
    field(p,fourcc("SCRO"),u32(0x03001234));field(p,fourcc("SCRV"),u32(5));
    field(p,fourcc("ZZZZ"),Bytes{0x56});return p;
}
void record4(Bytes& out,std::uint32_t type,const Bytes& payload,std::uint32_t id=0,std::uint32_t flags=0){
    put_u32(out,type);put_u32(out,static_cast<std::uint32_t>(payload.size()));
    put_u32(out,flags);put_u32(out,id);put_u32(out,0);put_bytes(out,payload);
}
Bytes plugin_fixture(bool compressed_script=false){
    Bytes f,hedr,header;
    put_u32(hedr,std::bit_cast<std::uint32_t>(1.0f));put_u32(hedr,3);put_u32(hedr,0x901);
    put_subrecord(header,fourcc("HEDR"),hedr);record4(f,fourcc("TES4"),header,0,1);
    const auto p=script_payload();Bytes raw;
    for(const auto& sub:p.fields)put_subrecord(raw,sub.type,p.view(sub));
    if(compressed_script){
        Bytes z;put_u32(z,static_cast<std::uint32_t>(raw.size()));auto n=compressBound(raw.size());z.resize(4+n);
        check(compress2(z.data()+4,&n,raw.data(),raw.size(),Z_BEST_SPEED)==Z_OK,"compressed test fixture");z.resize(4+n);
        record4(f,fourcc("SCPT"),z,0x800,compressed_record);
    }else record4(f,fourcc("SCPT"),raw,0x800);
    record4(f,fourcc("SCPT"),{},0x801,0x20);
    return f;
}
void string8(Bytes& b,std::string_view s){put_u8(b,static_cast<std::uint8_t>(s.size()));put_text(b,s);}
Bytes save_fixture(std::uint32_t width=2,std::uint32_t height=1,bool include_screenshot=true){
    Bytes body;put_u32(body,17);string8(body,"Protocol");put_u16(body,21);string8(body,"");
    put_u32(body,std::bit_cast<std::uint32_t>(0.0f));put_u32(body,0);put_bytes(body,Bytes(16,0));
    put_u32(body,14);put_u32(body,width);put_u32(body,height);
    if(include_screenshot)put_bytes(body,Bytes(6,0));
    Bytes f;put_text(f,"TES4SAVEGAME");put_u8(f,1);put_u8(f,2);put_bytes(f,Bytes(16,0));
    put_u32(f,0);put_u32(f,static_cast<std::uint32_t>(body.size()));put_bytes(f,body);
    put_u8(f,0); // master-list marker, intentionally not interpreted
    return f;
}
struct FixtureDirectory{
    std::filesystem::path dir;
    FixtureDirectory(){dir=std::filesystem::temp_directory_path()/
        ("tes4-oblivion-runtime-test-"+std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
        std::filesystem::create_directories(dir);}
    ~FixtureDirectory(){std::error_code ec;std::filesystem::remove_all(dir,ec);}
};
}
int main(){
 try{
    const auto p=script_payload();auto info=inspect_oblivion_script_payload(p,0x900);
    check(info.raw_form_id==0x900&&info.editor_id=="TechnicalScript"&&info.header.has_value(),"SCPT identification");
    check(info.header->unused==0x77553311&&info.header->script_type==0x100&&info.header->reference_count==2&&
          info.header->compiled_size==4&&info.header->variable_field==5,"SCHR exact fields and 32-bit type");
    check(info.has_compiled&&info.compiled_bytes==4&&info.has_source&&info.source_bytes==26,"opaque source/compiled counts");
    check(info.locals.size()==2&&info.locals[0].index==1&&info.locals[0].name=="ProbeA"&&info.locals[0].raw_flags==1&&
          info.locals[1].index==5&&info.locals[1].raw_flags==0xaabb0000,"SLSD+SCVR pairing and raw metadata");
    check(info.references.size()==2&&info.references[0].kind==OblivionReferenceKind::FormId&&
          info.references[0].value==0x03001234&&info.references[1].kind==OblivionReferenceKind::LocalVariable&&
          info.references[1].value==5,"SCRO/SCRV ordered raw references");
    check(info.compiled_and_reference_counts_match&&!info.variable_field_equals_local_count&&info.variable_field_equals_max_index&&
          info.unknown_fields==1,"ambiguous variable field diagnosed separately");
    RecordPayload legacy;field(legacy,fourcc("SCHD"),Bytes(16,0));field(legacy,fourcc("SCDA"),Bytes{});
    info=inspect_oblivion_script_payload(legacy,1);
    check(info.has_legacy_header&&info.legacy_header_bytes==16&&!info.header&&info.has_compiled&&info.compiled_bytes==0,
          "legacy SCHD preserved only as opaque metadata");
    auto stale=p;set32(stale.bytes,stale.fields[1].offset+4,100);
    info=inspect_oblivion_script_payload(stale,1);
    check(!info.compiled_and_reference_counts_match&&info.references.size()==2,"stale declared reference count not used for allocation");
    auto malformed=p;malformed.fields[1].size=19;
    reject([&]{(void)inspect_oblivion_script_payload(malformed,1);},ParseIssue::Malformed,"wrong SCHR size");
    malformed=p;malformed.fields[4].size=23;
    reject([&]{(void)inspect_oblivion_script_payload(malformed,1);},ParseIssue::Malformed,"wrong SLSD size");
    malformed=p;malformed.fields[8].size=3;
    reject([&]{(void)inspect_oblivion_script_payload(malformed,1);},ParseIssue::Malformed,"wrong SCRO size");
    malformed=p;malformed.fields.erase(malformed.fields.begin()+5);
    reject([&]{(void)inspect_oblivion_script_payload(malformed,1);},ParseIssue::Malformed,"missing local variable name");
    malformed=p;malformed.fields.erase(malformed.fields.begin()+4);
    reject([&]{(void)inspect_oblivion_script_payload(malformed,1);},ParseIssue::Malformed,"SCVR without SLSD");
    malformed=p;malformed.fields.push_back(malformed.fields[1]);
    reject([&]{(void)inspect_oblivion_script_payload(malformed,1);},ParseIssue::Malformed,"duplicate SCHR");
    malformed=p;malformed.fields.push_back(malformed.fields[2]);
    reject([&]{(void)inspect_oblivion_script_payload(malformed,1);},ParseIssue::Malformed,"duplicate SCDA");
    malformed=p;malformed.fields[0].size=5000;
    reject([&]{(void)inspect_oblivion_script_payload(malformed,1);},ParseIssue::Truncated,"script payload range");
    malformed=p;malformed.bytes[malformed.fields[0].offset+malformed.fields[0].size-1]='x';
    reject([&]{(void)inspect_oblivion_script_payload(malformed,1);},ParseIssue::Malformed,"nonterminated script name");
    malformed=p;malformed.fields.erase(malformed.fields.begin()+1);
    reject([&]{(void)inspect_oblivion_script_payload(malformed,1);},ParseIssue::Unsupported,"script header missing");
    auto limit=[&](auto member){OblivionScriptLimits l;l.*member=0;
        reject([&]{(void)inspect_oblivion_script_payload(p,1,l);},ParseIssue::Limit,"configured script inspection cap");};
    limit(&OblivionScriptLimits::max_payload_bytes);limit(&OblivionScriptLimits::max_fields);limit(&OblivionScriptLimits::max_locals);
    limit(&OblivionScriptLimits::max_references);limit(&OblivionScriptLimits::max_name_bytes);
    limit(&OblivionScriptLimits::max_source_bytes);limit(&OblivionScriptLimits::max_compiled_bytes);
    FixtureDirectory tmp;const auto path=tmp.dir/"Protocol.esm";
    write_test_file(path,plugin_fixture());auto plugin=Plugin::open(path);
    info=inspect_oblivion_script(plugin,1);
    check(info.raw_form_id==0x800&&info.compiled_and_reference_counts_match&&info.locals.size()==2,"actual classic plugin SCPT inspection");
    info=inspect_oblivion_script(plugin,2);check(info.deleted&&info.raw_form_id==0x801&&!info.header,"deleted SCPT metadata only");
    reject([&]{(void)inspect_oblivion_script(plugin,0);},ParseIssue::Unsupported,"not SCPT record");
    reject([&]{(void)inspect_oblivion_script(plugin,99);},ParseIssue::Malformed,"invalid record index");
    write_test_file(path,plugin_fixture(true));plugin=Plugin::open(path);
    check(inspect_oblivion_script(plugin,1).compiled_and_reference_counts_match,"compressed classic SCPT inspection");
    write_test_file(path,make_test_plugin());plugin=Plugin::open(path);
    reject([&]{(void)inspect_oblivion_script(plugin,1);},ParseIssue::Unsupported,"TES5 family not classic SCPT");

    const auto save=save_fixture();auto header=inspect_oblivion_ess(save);
    check(header.major==1&&header.minor==2&&header.header_version==0&&header.save_number==17&&header.level==21,"classic TES4Save header fields");
    check(header.screenshot_width==2&&header.screenshot_height==1&&header.screenshot_bytes==6&&header.declared_screenshot_size==14,
          "classic RGB screenshot metadata");
    check(header.screenshot_offset+header.screenshot_bytes==header.masters_offset&&header.masters_offset+1==save.size(),"save master-list offset after screenshot");
    for(std::size_t n=0;n<header.masters_offset;++n)
        reject_any([&]{(void)inspect_oblivion_ess(std::span(save).first(n));},"classic save truncated prefix rejected");
    auto bad=save;bad[0]='X';reject([&]{(void)inspect_oblivion_ess(bad);},ParseIssue::Unsupported,"wrong classic save magic");
    bad=save;set32(bad,34,header.header_bytes+1);
    reject([&]{(void)inspect_oblivion_ess(bad);},ParseIssue::Malformed,"inconsistent declared header length");
    reject([&]{(void)inspect_oblivion_ess(save_fixture(UINT32_MAX,UINT32_MAX,false));},ParseIssue::Limit,"screenshot multiplication protected");
    sky::runtime::Limits save_limits;save_limits.max_ess_screenshot_bytes=5;
    reject([&]{(void)inspect_oblivion_ess(save,save_limits);},ParseIssue::Limit,"configured screenshot cap");
    save_limits=sky::runtime::Limits{};save_limits.max_ess_header_bytes=1;
    reject([&]{(void)inspect_oblivion_ess(save,save_limits);},ParseIssue::Limit,"configured header cap");
    std::cout<<"Oblivion runtime: "<<checks<<" checks passed (SCPT + ESS metadata; no script execution/save restore)\n";
    return 0;
 }catch(const std::exception& e){std::cerr<<"Oblivion runtime test failure after "<<checks<<" checks: "<<e.what()<<'\n';return 1;}
}
