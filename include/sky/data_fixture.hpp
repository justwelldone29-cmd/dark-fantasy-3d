#pragma once
#include "sky/data.hpp"
#include <bit>
#include <fstream>
#include <stdexcept>

namespace sky::data::fixtures {

struct ArchiveFile {
    std::string path; // relative path, normalized to lowercase ASCII and BSA separators
    Bytes bytes;
};

// Deterministic, named, uncompressed BSA103/104/105 from invented test resources.
// Supports root files, multiple folders, nested folder names and empty files.
// Input order has no effect; duplicate normalized paths and hash collisions fail.
// A 256 MiB in-memory output cap applies in addition to the supplied Limits.
[[nodiscard]] Bytes make_test_archive(const std::vector<ArchiveFile>& files,
                                      std::uint32_t version=104, const Limits& limits={});

// Entirely invented test data. These helpers never import game resources.
inline void put_u8(Bytes& b, std::uint8_t v) { b.push_back(v); }
inline void put_u16(Bytes& b, std::uint16_t v) {
    b.push_back(static_cast<std::uint8_t>(v));
    b.push_back(static_cast<std::uint8_t>(v >> 8u));
}
inline void put_u32(Bytes& b, std::uint32_t v) {
    for (unsigned i = 0; i < 4; ++i) b.push_back(static_cast<std::uint8_t>(v >> (8u*i)));
}
inline void put_u64(Bytes& b, std::uint64_t v) {
    for (unsigned i = 0; i < 8; ++i) b.push_back(static_cast<std::uint8_t>(v >> (8u*i)));
}
inline void put_text(Bytes& b, std::string_view s, bool nul = false) {
    b.insert(b.end(),s.begin(),s.end());
    if(nul) b.push_back(0);
}
inline void put_bytes(Bytes& b, std::span<const std::uint8_t> v) {
    b.insert(b.end(), v.begin(), v.end());
}
inline void put_subrecord(Bytes& b, std::uint32_t type, std::span<const std::uint8_t> payload) {
    if (payload.size() > 0xffffu) throw std::invalid_argument("fixture: use an extended subrecord");
    put_u32(b,type); put_u16(b,static_cast<std::uint16_t>(payload.size())); put_bytes(b,payload);
}
inline void put_record(Bytes& b,std::uint32_t type,std::span<const std::uint8_t> payload,
                       std::uint32_t id=0,std::uint32_t flags=0,std::uint16_t version=44) {
    put_u32(b,type); put_u32(b,static_cast<std::uint32_t>(payload.size()));
    put_u32(b,flags); put_u32(b,id); put_u32(b,0); put_u16(b,version); put_u16(b,0);
    put_bytes(b,payload);
}
inline void put_group(Bytes& b,std::uint32_t label,std::int32_t group_type,
                      std::span<const std::uint8_t> payload) {
    put_u32(b,fourcc("GRUP")); put_u32(b,static_cast<std::uint32_t>(24+payload.size()));
    put_u32(b,label); put_u32(b,std::bit_cast<std::uint32_t>(group_type));
    put_u32(b,0); put_u32(b,0); put_bytes(b,payload);
}
inline Bytes make_test_plugin() {
    Bytes b, header, hedr, payload, edid, children;
    put_u32(hedr,std::bit_cast<std::uint32_t>(1.7f));
    put_u32(hedr,2); put_u32(hedr,0x801u);
    put_subrecord(header,fourcc("HEDR"),hedr);
    put_record(b,fourcc("TES4"),header,0,1);
    put_text(edid,"NativeProbeStatic",true);
    put_subrecord(payload,fourcc("EDID"),edid);
    put_record(children,fourcc("STAT"),payload,0x800u);
    put_group(b,fourcc("STAT"),0,children);
    return b;
}
inline Bytes make_test_bsa(std::uint32_t version=104) {
    if(version!=103 && version!=104 && version!=105) throw std::invalid_argument("fixture requires BSA 103/104/105");
    constexpr std::string_view folder="test";
    constexpr std::string_view name="probe.txt";
    constexpr std::string_view payload="Native archive probe\n";
    const std::uint32_t file_names_bytes=static_cast<std::uint32_t>(name.size()+1);
    const std::uint32_t folder_name_bytes=static_cast<std::uint32_t>(folder.size()+1);
    const std::uint32_t block_offset=36u+(version==105?24u:16u);
    const std::uint32_t data_offset=block_offset+1u+folder_name_bytes+16u+file_names_bytes;
    Bytes b;
    put_text(b,"BSA",true); put_u32(b,version); put_u32(b,36); put_u32(b,3);
    put_u32(b,1); put_u32(b,1); put_u32(b,folder_name_bytes); put_u32(b,file_names_bytes); put_u32(b,0);
    put_u64(b,0x0000006574047374ull); put_u32(b,1);
    if(version==105){put_u32(b,0);put_u64(b,block_offset+file_names_bytes);}
    else put_u32(b,block_offset+file_names_bytes);
    put_u8(b,static_cast<std::uint8_t>(folder_name_bytes)); put_text(b,folder,true);
    put_u64(b,0x9642c33f70056265ull); put_u32(b,static_cast<std::uint32_t>(payload.size())); put_u32(b,data_offset);
    put_text(b,name,true); put_text(b,payload);
    return b;
}
inline void write_test_file(const std::filesystem::path& path, std::span<const std::uint8_t> b) {
    std::ofstream out(path,std::ios::binary|std::ios::trunc);
    if(!out) throw std::runtime_error("cannot create invented fixture");
    out.write(reinterpret_cast<const char*>(b.data()),static_cast<std::streamsize>(b.size()));
    if(!out) throw std::runtime_error("cannot write invented fixture");
}
} // namespace sky::data::fixtures
