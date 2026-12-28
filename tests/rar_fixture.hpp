#pragma once
// Original synthetic stored RAR4/RAR5 fixtures. No vendor archives or game data.
#include "sky/data_fixture.hpp"
#include <limits>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>
#include <zlib.h>

namespace sky::test {
using data::Bytes;
using data::fixtures::put_u8;
using data::fixtures::put_u16;
using data::fixtures::put_u32;
using data::fixtures::put_text;
using data::fixtures::put_bytes;
struct RarFixtureMember {
    std::string name;
    Bytes bytes;
    std::uint32_t mode=0100600u; // invented UNIX regular-file metadata; never applied at extraction
    bool bad_crc=false;
    std::uint16_t additional_header_flags=0;
};
namespace rarfixture_detail {
inline std::uint32_t checksum(std::span<const std::uint8_t> b){
    if(b.size()>std::numeric_limits<uInt>::max())throw std::invalid_argument("fixture size exceeds small RAR writer");
    return static_cast<std::uint32_t>(::crc32(0L,b.data(),static_cast<uInt>(b.size())));
}
inline void vint(Bytes& b,std::uint64_t n){
    while(n>=128){put_u8(b,static_cast<std::uint8_t>((n&127u)|128u));n>>=7u;}
    put_u8(b,static_cast<std::uint8_t>(n));
}
inline void rar4_header(Bytes& out,std::uint8_t type,std::uint16_t flags,const Bytes& body){
    if(body.size()>65528u)throw std::invalid_argument("fixture RAR4 header too long");
    Bytes header;put_u8(header,type);put_u16(header,flags);put_u16(header,static_cast<std::uint16_t>(7+body.size()));put_bytes(header,body);
    put_u16(out,static_cast<std::uint16_t>(checksum(header)));put_bytes(out,header);
}
inline void rar5_header(Bytes& out,const Bytes& body){
    if(body.size()>65528u)throw std::invalid_argument("fixture RAR5 header too long");
    Bytes header;vint(header,body.size());put_bytes(header,body);put_u32(out,checksum(header));put_bytes(out,header);
}
}
// Extra metadata controls let defensive reader tests invent symlinks, bad CRCs,
// and volume flags. These archives are never used as game-resource packages.
inline Bytes make_rar_fixture_entries(const std::vector<RarFixtureMember>& members,
                                      bool rar5,std::uint16_t archive_flags=0){
    using namespace rarfixture_detail;
    Bytes out{0x52,0x61,0x72,0x21,0x1a,0x07};
    if(rar5){
        put_u8(out,1);put_u8(out,0);Bytes main;vint(main,1);vint(main,0);vint(main,archive_flags);rar5_header(out,main);
    }else{
        put_u8(out,0);rar4_header(out,0x73,archive_flags,Bytes(6,0));
    }
    for(const auto& m:members){
        if(m.name.empty()||m.name.size()>4096||m.bytes.size()>0x3fffffffu)
            throw std::invalid_argument("fixture RAR member exceeds limits");
        const auto n=static_cast<std::uint32_t>(m.bytes.size());
        const auto crc=checksum(m.bytes)^(m.bad_crc?1u:0u);
        Bytes body;
        if(rar5){
            // File header with data area and CRC32, stored method, Unix host.
            const bool dir=(m.mode&0170000u)==0040000u;
            if(dir&&n)throw std::invalid_argument("fixture directory cannot contain data");
            vint(body,2);vint(body,(dir?0u:2u)|m.additional_header_flags);if(!dir)vint(body,n);
            vint(body,dir?1u:4u);vint(body,n);vint(body,m.mode);if(!dir)put_u32(body,crc);
            vint(body,0);vint(body,1);vint(body,m.name.size());put_text(body,m.name);
            rar5_header(out,body);
        }else{
            // RAR4 packed/unpacked lengths, Unix mode, file CRC and stored method.
            put_u32(body,n);put_u32(body,n);put_u8(body,3);put_u32(body,crc);
            put_u32(body,0x58210000u);put_u8(body,20);put_u8(body,0x30);
            put_u16(body,static_cast<std::uint16_t>(m.name.size()));put_u32(body,m.mode);put_text(body,m.name);
            const bool dir=(m.mode&0170000u)==0040000u;
            rar4_header(out,0x74,static_cast<std::uint16_t>(0x8000u|(dir?0xe0u:0u)|m.additional_header_flags),body);
        }
        put_bytes(out,m.bytes);
    }
    if(rar5){Bytes end;vint(end,5);vint(end,0);vint(end,0);rar5_header(out,end);}
    else rar4_header(out,0x7b,0,{});
    return out;
}
inline Bytes make_rar_fixture(const std::vector<std::pair<std::string,Bytes>>& members,bool rar5){
    std::vector<RarFixtureMember> entries;entries.reserve(members.size());
    for(const auto& [name,bytes]:members)entries.push_back({name,bytes});
    return make_rar_fixture_entries(entries,rar5);
}
} // namespace sky::test
