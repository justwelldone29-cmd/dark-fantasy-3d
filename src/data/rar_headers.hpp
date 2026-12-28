#pragma once
// Independent, bounded RAR4/5 raw header inventory for checksum verification.
// This layer does not decompress or recover data: libarchive performs decoding.
#include "sky/data.hpp"
#include "sky/zip_import.hpp"
#include <algorithm>
#include <array>
#include <limits>
#include <optional>
#include <span>
#include <string>
#include <vector>
#include <zlib.h>

namespace sky::archiveimport::detail {
struct RawMember {std::uint64_t size=0;std::optional<std::uint32_t> crc;};
namespace raw_rar {
using data::Bytes;
using data::ErrorCode;
using data::read_u16;
using data::read_u32;
[[noreturn]] inline void fail(ErrorCode code,std::uint64_t off,const char* why){
    throw data::DataError(code,off,std::string("RAR header audit: ")+why);
}
inline void cancel(const zipimport::CancelCallback& cb){if(cb&&cb())fail(ErrorCode::io,0,"cancelled");}
inline void bounds(std::uint64_t end,std::uint64_t off,std::uint64_t n){
    if(off>end||n>end-off)fail(ErrorCode::truncated,off,"block extends beyond archive");
}
inline std::uint32_t crc(std::span<const std::uint8_t> b,std::uint32_t initial=0){
    if(b.size()>std::numeric_limits<uInt>::max())fail(ErrorCode::limit,0,"CRC chunk exceeds zlib capacity");
    return static_cast<std::uint32_t>(::crc32(initial,b.data(),static_cast<uInt>(b.size())));
}
inline std::uint64_t vint(std::span<const std::uint8_t> b,std::size_t& p,std::uint64_t off){
    std::uint64_t result=0;
    for(unsigned i=0;i<10;++i){
        if(p>=b.size())fail(ErrorCode::truncated,off+p,"truncated variable integer");
        const auto c=b[p++];if(i==9&&(c&0xfeu))fail(ErrorCode::malformed,off+p,"oversized variable integer");
        result|=static_cast<std::uint64_t>(c&127u)<<(7u*i);
        if((c&128u)==0)return result;
    }
    fail(ErrorCode::malformed,off+p,"invalid variable integer");
}
struct Budget {
    const zipimport::Limits& limits;std::uint64_t used=0,blocks=0;
    void add(std::uint64_t bytes,std::uint64_t at){
        if(bytes>limits.max_metadata_bytes-used)fail(ErrorCode::limit,at,"header metadata budget exceeded");
        used+=bytes;
    }
    void block(std::uint64_t bytes,std::uint64_t at){
        // Bound non-file service blocks as well as exposed file members.
        const auto max=static_cast<std::uint64_t>(limits.max_entries);
        if(++blocks>max&&blocks-max>max&&blocks-max-max>1024)
            fail(ErrorCode::limit,at,"too many RAR header blocks");
        add(bytes,at);
    }
    void member(std::vector<RawMember>& out,RawMember item,std::uint64_t at){
        if(out.size()>=limits.max_entries)fail(ErrorCode::limit,at,"too many RAR members");
        add(sizeof(RawMember),at);out.push_back(std::move(item));
    }
};
template<class Reader> std::vector<std::uint8_t> read(const Reader& f,std::uint64_t at,std::size_t n){
    bounds(f.size,at,n);Bytes b(n);f.read(at,std::span<std::uint8_t>(b));return b;
}
template<class Reader> std::uint32_t crc_stream(const Reader& f,std::uint64_t at,std::uint64_t n,
                                              std::uint32_t checksum,const zipimport::CancelCallback& cb){
    Bytes b(256*1024);
    while(n){cancel(cb);const auto part=static_cast<std::size_t>(std::min<std::uint64_t>(n,b.size()));
        auto bytes=std::span<std::uint8_t>(b).first(part);f.read(at,bytes);checksum=crc(bytes,checksum);at+=part;n-=part;}
    return checksum;
}
template<class Reader> std::vector<RawMember> scan4(const Reader& f,const zipimport::Limits& limits,const zipimport::CancelCallback& cb){
    std::vector<RawMember> out;Budget budget{limits};std::uint64_t pos=7;bool main=false;
    while(pos<f.size){
        cancel(cb);const auto base=read(f,pos,7);const auto type=base[2];const auto flags=read_u16(base,3),length=read_u16(base,5);
        if(length<7)fail(ErrorCode::malformed,pos,"invalid RAR4 header length");
        budget.block(length,pos);const auto h=read(f,pos,length);
        std::uint64_t packed=0;
        if(flags&0x8000u){if(length<11)fail(ErrorCode::malformed,pos,"RAR4 long block lacks data size");packed=read_u32(h,7);}
        if(!main&&type!=0x73)fail(ErrorCode::malformed,pos,"RAR4 main header missing");
        const bool file=type==0x74||type==0x7a;
        if(type==0x73){
            if(main||length<13||packed!=0)fail(ErrorCode::malformed,pos,"invalid duplicate or short RAR4 main header");
            if(flags&0x0101u)fail(ErrorCode::unsupported,pos,"multivolume RAR4 unsupported");
            if(flags&0x0080u)fail(ErrorCode::unsupported,pos,"encrypted RAR4 headers unsupported");
            main=true;
        }else if(file){
            if((flags&0x8000u)==0||length<32)fail(ErrorCode::malformed,pos,"short RAR4 file header");
            if(flags&3u)fail(ErrorCode::unsupported,pos,"split RAR4 file member unsupported");
            if(flags&4u)fail(ErrorCode::unsupported,pos,"encrypted RAR4 member unsupported");
            std::uint64_t size=read_u32(h,11);std::size_t name_at=32;
            if(flags&0x0100u){
                if(length<40)fail(ErrorCode::truncated,pos,"missing RAR4 high size words");
                packed|=static_cast<std::uint64_t>(read_u32(h,32))<<32u;
                size|=static_cast<std::uint64_t>(read_u32(h,36))<<32u;name_at=40;
            }
            const auto name_length=read_u16(h,26);
            if(name_length==0||name_length>length-name_at)fail(ErrorCode::malformed,pos,"invalid RAR4 file name length");
            if(h[15]<=2u&&(read_u32(h,28)&0x400u))fail(ErrorCode::malformed,pos,"RAR4 Windows reparse point unsupported");
            if(!(flags&0x0200u)&&std::find(h.begin()+static_cast<std::ptrdiff_t>(name_at),h.begin()+static_cast<std::ptrdiff_t>(name_at+name_length),0)!=h.begin()+static_cast<std::ptrdiff_t>(name_at+name_length))
                fail(ErrorCode::malformed,pos,"embedded NUL in RAR4 member name");
            if(type==0x74){
                if(size>limits.max_entry_bytes)fail(ErrorCode::limit,pos,"RAR4 member exceeds unpacked byte limit");
                budget.member(out,{size,read_u32(h,16)},pos);
            }
        }else if(type==0x7b){
            if(flags&9u)fail(ErrorCode::unsupported,pos,"RAR4 end marker indicates split volume");
            if(packed)fail(ErrorCode::malformed,pos,"RAR4 end marker has data");
        }else if(type<0x75||type>0x79){
            fail(ErrorCode::unsupported,pos,"unsupported RAR4 block type");
        }
        const auto payload=pos+length;bounds(f.size,payload,packed);
        auto checksum=crc(std::span<const std::uint8_t>(h).subspan(2));
        // Legacy comment/protect/service blocks use the checksum over the
        // complete block, including its associated data. File headers, in
        // contrast, carry a separate uncompressed member CRC32.
        if(!file&&type>=0x75&&type<=0x79&&packed)checksum=crc_stream(f,payload,packed,checksum,cb);
        if(static_cast<std::uint16_t>(checksum)!=read_u16(h))fail(ErrorCode::malformed,pos,"RAR4 header CRC mismatch");
        pos=payload+packed;
        if(type==0x7b){if(pos!=f.size)fail(ErrorCode::unsupported,pos,"trailing data after RAR4 end marker unsupported");return out;}
    }
    fail(ErrorCode::truncated,pos,"explicit RAR4 end marker missing");
}
inline void extras5(std::span<const std::uint8_t> b,std::uint64_t at){
    std::size_t p=0;
    while(p<b.size()){
        const auto n=vint(b,p,at);if(n==0||n>b.size()-p)fail(ErrorCode::malformed,at+p,"invalid RAR5 extra record length");
        const auto record=b.subspan(p,static_cast<std::size_t>(n));std::size_t q=0;
        const auto type=vint(record,q,at+p);
        if(type==1)fail(ErrorCode::unsupported,at+p,"encrypted RAR5 member unsupported");
        if(type==5)fail(ErrorCode::malformed,at+p,"RAR5 file redirection/link unsupported");
        p+=static_cast<std::size_t>(n);
    }
}
template<class Reader> std::vector<RawMember> scan5(const Reader& f,const zipimport::Limits& limits,const zipimport::CancelCallback& cb){
    std::vector<RawMember> out;Budget budget{limits};std::uint64_t pos=8;bool main=false;
    while(pos<f.size){
        cancel(cb);const auto check=read(f,pos,4);
        Bytes length_encoding;std::uint64_t length=0;
        for(unsigned i=0;i<3;++i){
            const auto b=read(f,pos+4+i,1)[0];length_encoding.push_back(b);length|=static_cast<std::uint64_t>(b&127u)<<(7u*i);
            if(!(b&128u))break;
            if(i==2)fail(ErrorCode::limit,pos,"RAR5 header length exceeds three-byte representation");
        }
        if(length==0)fail(ErrorCode::malformed,pos,"empty RAR5 header");
        budget.block(4ull+length_encoding.size()+length,pos);
        const auto body_at=pos+4+length_encoding.size();const auto h=read(f,body_at,static_cast<std::size_t>(length));
        if(crc(h,crc(length_encoding))!=read_u32(check))fail(ErrorCode::malformed,pos,"RAR5 header CRC mismatch");
        std::size_t p=0;const auto type=vint(h,p,body_at),flags=vint(h,p,body_at);
        if(flags&0x18u)fail(ErrorCode::unsupported,pos,"split RAR5 block unsupported");
        const auto extra=(flags&1u)?vint(h,p,body_at):0u;
        const auto packed=(flags&2u)?vint(h,p,body_at):0u;
        if(extra>h.size()-p)fail(ErrorCode::malformed,pos,"RAR5 extra area exceeds header");
        const auto fields=std::span<const std::uint8_t>(h).first(h.size()-static_cast<std::size_t>(extra));
        if(!main&&type!=1&&type!=4)fail(ErrorCode::malformed,pos,"RAR5 main header missing");
        if(type==1){
            if(main||packed)fail(ErrorCode::malformed,pos,"invalid duplicate RAR5 main header");
            const auto archive_flags=vint(fields,p,body_at);
            if(archive_flags&3u)fail(ErrorCode::unsupported,pos,"multivolume RAR5 unsupported");
            main=true;
        }else if(type==2||type==3){
            const auto file_flags=vint(fields,p,body_at),size=vint(fields,p,body_at);
            const auto attributes=vint(fields,p,body_at);
            if(file_flags&8u)fail(ErrorCode::unsupported,pos,"RAR5 member has unknown unpacked size");
            if(file_flags&2u){if(fields.size()-p<4)fail(ErrorCode::truncated,pos,"missing RAR5 modification time");p+=4;}
            std::optional<std::uint32_t> expected_crc;
            if(file_flags&4u){if(fields.size()-p<4)fail(ErrorCode::truncated,pos,"missing RAR5 data CRC");expected_crc=read_u32(fields,p);p+=4;}
            (void)vint(fields,p,body_at); // compression information
            const auto host=vint(fields,p,body_at);
            if(host==0u&&(attributes&0x400u))fail(ErrorCode::malformed,pos,"RAR5 Windows reparse point unsupported");
            const auto name_length=vint(fields,p,body_at);
            if(name_length==0||name_length>fields.size()-p)fail(ErrorCode::malformed,pos,"invalid RAR5 member name length");
            const auto name=fields.subspan(p,static_cast<std::size_t>(name_length));
            if(std::find(name.begin(),name.end(),0)!=name.end())fail(ErrorCode::malformed,pos,"embedded NUL in RAR5 member name");
            if(extra)extras5(std::span<const std::uint8_t>(h).last(static_cast<std::size_t>(extra)),body_at+fields.size());
            if(type==2){
                if(size>limits.max_entry_bytes)fail(ErrorCode::limit,pos,"RAR5 member exceeds unpacked byte limit");
                budget.member(out,{size,expected_crc},pos);
            }
        }else if(type==4){fail(ErrorCode::unsupported,pos,"encrypted RAR5 headers unsupported");}
        else if(type==5){
            if(packed)fail(ErrorCode::malformed,pos,"RAR5 end marker has data");
            if(vint(fields,p,body_at)&1u)fail(ErrorCode::unsupported,pos,"RAR5 end marker indicates split volume");
        }else if(!(flags&4u)){fail(ErrorCode::unsupported,pos,"unknown mandatory RAR5 header type");}
        const auto payload=body_at+length;bounds(f.size,payload,packed);pos=payload+packed;
        if(type==5){if(pos!=f.size)fail(ErrorCode::unsupported,pos,"trailing data after RAR5 end marker unsupported");return out;}
    }
    fail(ErrorCode::truncated,pos,"explicit RAR5 end marker missing");
}
} // namespace raw_rar
// The Reader supplies a retained, bounded positional source and known size.
template<class Reader> std::vector<RawMember> scan_raw_rar_headers(const Reader& f,bool v5,
        const zipimport::Limits& limits,const zipimport::CancelCallback& cancelled){
    using namespace raw_rar;
    cancel(cancelled);
    constexpr std::array<std::uint8_t,7> sig4{0x52,0x61,0x72,0x21,0x1a,0x07,0};
    constexpr std::array<std::uint8_t,8> sig5{0x52,0x61,0x72,0x21,0x1a,0x07,1,0};
    const auto sig=read(f,0,v5?8:7);
    if(v5?!std::equal(sig.begin(),sig.end(),sig5.begin()):!std::equal(sig.begin(),sig.end(),sig4.begin()))
        fail(ErrorCode::malformed,0,"RAR signature mismatch");
    return v5?scan5(f,limits,cancelled):scan4(f,limits,cancelled);
}
} // namespace sky::archiveimport::detail
