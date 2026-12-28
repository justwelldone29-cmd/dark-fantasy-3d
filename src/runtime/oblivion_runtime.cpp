#include "sky/runtime.hpp"
#include "sky/data.hpp"

#include <algorithm>
#include <array>
#include <limits>

namespace sky::runtime {
namespace {
[[noreturn]] void reject(ParseIssue issue,std::size_t off,const char* text) {
    throw ParseError(issue,off,text);
}
std::string script_name(std::span<const std::uint8_t> v,std::size_t off,std::size_t max) {
    if(v.empty()||v.back()!=0 || std::find(v.begin(),v.end()-1,0)!=v.end()-1)
        reject(ParseIssue::Malformed,off,"script name is not a single NUL-terminated string");
    if(v.size()-1>max)reject(ParseIssue::Limit,off,"script name limit");
    return std::string(reinterpret_cast<const char*>(v.data()),v.size()-1);
}
std::span<const std::uint8_t> field_view(const sky::data::RecordPayload& p,const sky::data::Subrecord& field) {
    if(field.offset>p.bytes.size() || field.size>p.bytes.size()-field.offset)
        reject(ParseIssue::Truncated,field.offset,"script subrecord extent outside payload");
    return std::span(p.bytes).subspan(field.offset,field.size);
}
void exact(std::span<const std::uint8_t> v,std::size_t size,std::size_t off,const char* error) {
    if(v.size()!=size)reject(ParseIssue::Malformed,off,error);
}
class EssReader {
public:
    explicit EssReader(std::span<const std::uint8_t> bytes,std::size_t base=0):b_(bytes),base_(base){}
    std::size_t position()const noexcept{return base_+i_;}
    std::span<const std::uint8_t> take(std::size_t n){
        if(n>b_.size()-i_)reject(ParseIssue::Truncated,position(),"truncated TES4 save header");
        auto v=b_.subspan(i_,n);i_+=n;return v;
    }
    std::uint8_t u8(){return take(1)[0];}
    std::uint16_t u16(){return data::read_u16(take(2));}
    std::uint32_t u32(){return data::read_u32(take(4));}
    std::size_t remaining()const noexcept{return b_.size()-i_;}
    void skip_str8(){auto n=u8();take(n);}
private:
    std::span<const std::uint8_t> b_;std::size_t base_=0,i_=0;
};
}

OblivionScriptInfo inspect_oblivion_script_payload(const data::RecordPayload& p,std::uint32_t raw_form_id,
                                                   const OblivionScriptLimits& l) {
    using data::fourcc;
    if(p.bytes.size()>l.max_payload_bytes || p.fields.size()>l.max_fields)
        reject(ParseIssue::Limit,0,"script record exceeds inspection bounds");
    OblivionScriptInfo out;out.raw_form_id=raw_form_id;
    bool has_edid=false;
    std::optional<OblivionScriptLocal> pending;
    std::size_t total_names=0;
    auto name=[&](std::span<const std::uint8_t> v,std::size_t off){
        // Bound cumulative copied name bytes by payload budget as well as each name.
        if(v.size()>l.max_payload_bytes-total_names)reject(ParseIssue::Limit,off,"script names exceed copy budget");
        total_names+=v.size();return script_name(v,off,l.max_name_bytes);
    };
    for(const auto& field:p.fields){
        auto v=field_view(p,field);const auto off=field.offset;
        if(pending&&field.type!=fourcc("SCVR"))
            reject(ParseIssue::Malformed,off,"SLSD missing adjacent SCVR variable name");
        switch(field.type){
            case fourcc("EDID"):
                if(has_edid)reject(ParseIssue::Malformed,off,"duplicate SCPT EDID");
                out.editor_id=name(v,off);has_edid=true;break;
            case fourcc("SCHR"):
                if(out.header)reject(ParseIssue::Malformed,off,"duplicate SCHR");
                exact(v,20,off,"classic SCHR must be 20 bytes");
                out.header=OblivionScriptHeader{data::read_u32(v),data::read_u32(v,4),data::read_u32(v,8),
                                        data::read_u32(v,12),data::read_u32(v,16)};
                break;
            case fourcc("SCHD"):
                if(out.has_legacy_header)reject(ParseIssue::Malformed,off,"duplicate legacy SCHD");
                out.has_legacy_header=true;out.legacy_header_bytes=v.size();break;
            case fourcc("SCDA"):
                if(out.has_compiled)reject(ParseIssue::Malformed,off,"duplicate SCDA");
                if(v.size()>l.max_compiled_bytes)reject(ParseIssue::Limit,off,"compiled script byte limit");
                out.has_compiled=true;out.compiled_bytes=v.size();break;
            case fourcc("SCTX"):
                if(out.has_source)reject(ParseIssue::Malformed,off,"duplicate SCTX");
                if(v.size()>l.max_source_bytes)reject(ParseIssue::Limit,off,"script source byte limit");
                out.has_source=true;out.source_bytes=v.size();break;
            case fourcc("SLSD"):
                exact(v,24,off,"classic SLSD must be 24 bytes");
                if(out.locals.size()>=l.max_locals)reject(ParseIssue::Limit,off,"script variable count limit");
                pending=OblivionScriptLocal{data::read_u32(v),data::read_u32(v,16),{}};break;
            case fourcc("SCVR"):
                if(!pending)reject(ParseIssue::Malformed,off,"SCVR without preceding SLSD");
                pending->name=name(v,off);out.locals.push_back(std::move(*pending));pending.reset();break;
            case fourcc("SCRO"):case fourcc("SCRV"):
                exact(v,4,off,"classic script reference must be 4 bytes");
                if(out.references.size()>=l.max_references)reject(ParseIssue::Limit,off,"script reference count limit");
                out.references.push_back({field.type==fourcc("SCRO")?OblivionReferenceKind::FormId:
                                              OblivionReferenceKind::LocalVariable,data::read_u32(v)});break;
            default:++out.unknown_fields;break;
        }
    }
    if(pending)reject(ParseIssue::Malformed,p.bytes.size(),"SCPT ends with unnamed SLSD");
    if(!out.header&&!out.has_legacy_header)reject(ParseIssue::Unsupported,0,"SCPT contains no recognized script header");
    if(out.header){
        out.compiled_and_reference_counts_match=out.header->reference_count==out.references.size() &&
            out.header->compiled_size==out.compiled_bytes;
        out.variable_field_equals_local_count=out.header->variable_field==out.locals.size();
        std::uint32_t max_index=0;
        for(const auto& local:out.locals)max_index=std::max(max_index,local.index);
        out.variable_field_equals_max_index=out.header->variable_field==max_index;
    }
    return out;
}

OblivionScriptInfo inspect_oblivion_script(const data::Plugin& plugin,std::size_t index,
                                           const OblivionScriptLimits& limits) {
    if(plugin.header().format!=data::PluginFormat::Oblivion)
        reject(ParseIssue::Unsupported,0,"SCPT inspector requires classic 20-byte TES4 plugin framing");
    if(index>=plugin.records().size())reject(ParseIssue::Malformed,0,"SCPT record ordinal outside plugin");
    const auto& record=plugin.records()[index];
    if(record.type!=data::fourcc("SCPT"))reject(ParseIssue::Unsupported,record.offset,"not a classic SCPT record");
    if(record.deleted()){OblivionScriptInfo info;info.raw_form_id=record.form_id;info.deleted=true;return info;}
    // Check an uncompressed size before reading; compressed expansion is bounded
    // by the Plugin's data::Limits, then by the narrower inspection cap.
    if(!record.compressed()&&record.data_size>limits.max_payload_bytes)
        reject(ParseIssue::Limit,record.offset,"SCPT payload size limit");
    return inspect_oblivion_script_payload(plugin.read_record(index),record.form_id,limits);
}

OblivionEssHeader inspect_oblivion_ess(std::span<const std::uint8_t> bytes,const Limits& limits) {
    EssReader r(bytes);
    constexpr std::string_view magic="TES4SAVEGAME";
    const auto prefix=r.take(magic.size());
    if(!std::equal(prefix.begin(),prefix.end(),magic.begin()))
        reject(ParseIssue::Unsupported,0,"not a classic TES4SAVEGAME save");
    OblivionEssHeader out;
    out.major=r.u8();out.minor=r.u8();r.take(16); // executable SYSTEMTIME; not retained
    out.header_version=r.u32();out.header_bytes=r.u32();
    if(out.header_bytes>limits.max_ess_header_bytes &&
        out.header_bytes-limits.max_ess_header_bytes>limits.max_ess_screenshot_bytes)
        reject(ParseIssue::Limit,r.position(),"TES4 save header including screenshot exceeds limit");
    const auto base=r.position();
    EssReader h(r.take(out.header_bytes),base);
    out.save_number=h.u32();h.skip_str8(); // player name
    out.level=h.u16();h.skip_str8(); // player location
    h.take(4+4+16); // days, ticks, SYSTEMTIME (unneeded)
    out.declared_screenshot_size=h.u32();out.screenshot_width=h.u32();out.screenshot_height=h.u32();
    if(h.position()-base>limits.max_ess_header_bytes)
        reject(ParseIssue::Limit,h.position(),"TES4 save metadata exceeds limit");
    const auto pixels=std::uint64_t(out.screenshot_width)*out.screenshot_height;
    if(pixels>limits.max_ess_screenshot_bytes/3u || pixels>std::numeric_limits<std::size_t>::max()/3u)
        reject(ParseIssue::Limit,h.position(),"TES4 screenshot extent exceeds limit");
    out.screenshot_offset=h.position();out.screenshot_bytes=static_cast<std::size_t>(pixels*3u);
    h.take(out.screenshot_bytes);
    if(h.remaining()!=0)reject(ParseIssue::Malformed,h.position(),"TES4 header size does not match RGB screenshot extent");
    out.masters_offset=r.position(); // master list follows; no body interpretation
    return out;
}
} // namespace sky::runtime
