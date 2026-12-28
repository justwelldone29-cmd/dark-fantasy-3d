#include "sky/data.hpp"
#include "sky/data_fixture.hpp"

#include <algorithm>
#include <array>
#include <bit>
#include <cerrno>
#include <cmath>
#include <fstream>
#include <limits>
#include <string>
#include <tuple>
#include <utility>
#include <zlib.h>
#if defined(__unix__) || defined(__ANDROID__) || defined(__APPLE__)
#define SKY_DATA_POSIX_FD 1
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#else
#define SKY_DATA_POSIX_FD 0
#endif

namespace sky::data {
namespace detail {
struct PluginIndex {
    std::vector<Record> records;
    std::vector<Group> groups;
    PluginHeader header;
};
struct FileDescriptor {
    int fd=-1;
    FileDescriptor()=default;
    FileDescriptor(const FileDescriptor&)=delete;
    FileDescriptor& operator=(const FileDescriptor&)=delete;
    ~FileDescriptor(){
#if SKY_DATA_POSIX_FD
        if(fd>=0) (void)::close(fd);
#endif
    }
};
}
namespace {

[[noreturn]] void fail(ErrorCode code, std::uint64_t offset, std::string message) {
    throw DataError(code, offset, std::move(message));
}

void check_span(std::size_t size, std::size_t offset, std::size_t n) {
    if (offset > size || n > size - offset)
        fail(ErrorCode::truncated, offset, "field exceeds its containing buffer");
}
void check_range(std::uint64_t end, std::uint64_t offset, std::uint64_t n, const char* message) {
    if (offset > end || n > end - offset)
        fail(ErrorCode::truncated, offset, message);
}

std::shared_ptr<const detail::FileDescriptor> retain_descriptor(int borrowed_fd,
        const std::filesystem::path& display_name, const Limits& limits) {
    const auto name=display_name.string();
    if(name.size()>limits.max_name_bytes) fail(ErrorCode::limit,0,"descriptor display name exceeds limit");
    if(name.find_first_of("/\\")!=std::string::npos)
        fail(ErrorCode::malformed,0,"descriptor display name must be a basename");
    (void)normalize_asset_path(name);
#if SKY_DATA_POSIX_FD
    auto retained=std::make_shared<detail::FileDescriptor>();
    do {retained->fd=::fcntl(borrowed_fd,F_DUPFD_CLOEXEC,0);} while(retained->fd<0 && errno==EINTR);
    if(retained->fd<0) fail(ErrorCode::io,0,"cannot duplicate data descriptor");
    const auto flags=::fcntl(retained->fd,F_GETFL);
    if(flags<0 || (flags&O_ACCMODE)==O_WRONLY)
        fail(ErrorCode::io,0,"data descriptor is not readable");
#ifdef O_PATH
    if((flags&O_PATH)!=0) fail(ErrorCode::io,0,"data descriptor is not opened for reading");
#endif
    return retained;
#else
    (void)borrowed_fd;
    fail(ErrorCode::unsupported,0,"descriptor imports require POSIX pread");
#endif
}

class File {
public:
    File(const std::filesystem::path& path, const Limits& limits,
         std::shared_ptr<const detail::FileDescriptor> descriptor = {}) : descriptor_(std::move(descriptor)) {
        if(descriptor_){
#if SKY_DATA_POSIX_FD
            struct stat attr{};
            int rc;
            do {rc=::fstat(descriptor_->fd,&attr);} while(rc<0&&errno==EINTR);
            if(rc!=0 || !S_ISREG(attr.st_mode) || attr.st_size<0)
                fail(ErrorCode::io,0,"data descriptor must be a readable regular file with known length");
            size_=static_cast<std::uint64_t>(attr.st_size);
            if(size_>limits.max_file_size) fail(ErrorCode::limit,0,"data descriptor exceeds size limit");
            return;
#else
            fail(ErrorCode::unsupported,0,"descriptor imports require POSIX pread");
#endif
        }
        std::error_code ec;
        if(!std::filesystem::is_regular_file(path,ec) || ec)
            fail(ErrorCode::io,0,"data path is not a regular file");
        in_.open(path,std::ios::binary);
        if (!in_) fail(ErrorCode::io, 0, "cannot open data file");
        in_.seekg(0, std::ios::end);
        auto n = in_.tellg();
        if (n < 0) fail(ErrorCode::io,0,"cannot determine data length");
        size_ = static_cast<std::uint64_t>(n);
        if (size_ > limits.max_file_size) fail(ErrorCode::limit,0,"data file exceeds size limit");
        in_.seekg(0,std::ios::beg);
        if(!in_) fail(ErrorCode::io,0,"cannot rewind data file");
    }
    [[nodiscard]] std::uint64_t size() const noexcept { return size_; }
    void read_into(std::uint64_t offset, std::span<std::uint8_t> dst) {
        check_range(size_,offset,dst.size(),"read exceeds file length");
        if(dst.empty()) return;
        if(descriptor_){
#if SKY_DATA_POSIX_FD
            if(offset>static_cast<std::uint64_t>(std::numeric_limits<off_t>::max()) ||
               dst.size()>static_cast<std::uint64_t>(std::numeric_limits<off_t>::max())-offset)
                fail(ErrorCode::limit,offset,"read exceeds descriptor offset range");
            std::size_t done=0;
            while(done<dst.size()){
                const auto n=std::min(dst.size()-done,static_cast<std::size_t>(std::numeric_limits<ssize_t>::max()));
                ssize_t count;
                do { count=::pread(descriptor_->fd,dst.data()+done,n,static_cast<off_t>(offset+done)); }
                while(count<0&&errno==EINTR);
                if(count<0) fail(ErrorCode::io,offset+done,"cannot read seekable data descriptor");
                if(count==0) fail(ErrorCode::truncated,offset+done,"short read from data descriptor");
                done+=static_cast<std::size_t>(count);
            }
            return;
#else
            fail(ErrorCode::unsupported,0,"descriptor imports require POSIX pread");
#endif
        }
        if (offset > static_cast<std::uint64_t>(std::numeric_limits<std::streamoff>::max()) ||
            dst.size() > static_cast<std::size_t>(std::numeric_limits<std::streamsize>::max()))
            fail(ErrorCode::limit,offset,"read exceeds stream representation");
        if(position_!=offset){
            in_.clear();
            in_.seekg(static_cast<std::streamoff>(offset),std::ios::beg);
            if(!in_) fail(ErrorCode::io,offset,"cannot seek data file");
        }
        in_.read(reinterpret_cast<char*>(dst.data()),static_cast<std::streamsize>(dst.size()));
        if(in_.gcount()!=static_cast<std::streamsize>(dst.size()))
            fail(ErrorCode::truncated,offset,"short read from data file");
        position_=offset+dst.size();
    }
    template<std::size_t N> std::array<std::uint8_t,N> fixed(std::uint64_t offset) {
        std::array<std::uint8_t,N> result{};
        read_into(offset,result);
        return result;
    }
    Bytes bytes(std::uint64_t offset, std::size_t n) {
        check_range(size_,offset,n,"read exceeds file length");
        Bytes result(n);
        read_into(offset,result);
        return result;
    }
private:
    std::shared_ptr<const detail::FileDescriptor> descriptor_;
    std::ifstream in_;
    std::uint64_t size_=0, position_=0;
};

void add_budget(std::uint64_t& used, std::uint64_t extra, const Limits& lim, std::uint64_t off) {
    if(used>lim.max_metadata_bytes || extra>lim.max_metadata_bytes-used)
        fail(ErrorCode::limit,off,"metadata allocation budget exceeded");
    used+=extra;
}

std::string nul_name(std::span<const std::uint8_t> bytes, std::uint64_t off, bool allow_empty=false) {
    if (bytes.empty() || bytes.back()!=0)
        fail(ErrorCode::malformed,off,"name lacks a terminator");
    if (bytes.size()==1 && !allow_empty)
        fail(ErrorCode::malformed,off,"empty name");
    if(std::find(bytes.begin(),bytes.end()-1,0)!=bytes.end()-1)
        fail(ErrorCode::malformed,off,"name has an embedded NUL");
    return std::string(bytes.begin(),bytes.end()-1);
}

Bytes decode_zlib(std::span<const std::uint8_t> src, std::uint32_t expected,
                  std::uint32_t cap, std::uint64_t offset) {
    if(expected>cap) fail(ErrorCode::limit,offset,"zlib output would exceed configured limit");
    if(src.empty()) fail(ErrorCode::truncated,offset,"empty compressed zlib stream");
    if(src.size()>std::numeric_limits<uInt>::max() || expected==std::numeric_limits<uInt>::max())
        fail(ErrorCode::limit,offset,"compressed stream exceeds zlib one-shot capacity");
    // Reserve one extra output byte to detect streams that lie about their uncompressed size.
    Bytes out(static_cast<std::size_t>(expected)+1);
    z_stream z{};
    z.next_in=const_cast<Bytef*>(reinterpret_cast<const Bytef*>(src.data()));
    z.avail_in=static_cast<uInt>(src.size());
    z.next_out=reinterpret_cast<Bytef*>(out.data());
    z.avail_out=static_cast<uInt>(out.size());
    if(inflateInit(&z)!=Z_OK) fail(ErrorCode::malformed,offset,"cannot initialize zlib decompression");
    const int status=inflate(&z,Z_FINISH);
    const auto consumed=z.total_in, produced=z.total_out;
    inflateEnd(&z);
    if(status!=Z_STREAM_END || consumed!=src.size() || produced!=expected)
        fail(ErrorCode::malformed,offset,"invalid zlib stream, trailing data or size mismatch");
    out.resize(expected);
    return out;
}

// xxHash32 checksum from the public algorithm specification (seed zero).
// This is an independent small implementation, not a copied library routine.
std::uint32_t checksum32(std::span<const std::uint8_t> bytes) {
    constexpr std::uint32_t p1=0x9E3779B1u,p2=0x85EBCA77u,p3=0xC2B2AE3Du,p4=0x27D4EB2Fu,p5=0x165667B1u;
    std::size_t i=0;
    std::uint32_t h=p5;
    if(bytes.size()>=16){
        std::array<std::uint32_t,4> state{p1+p2,p2,0u,0u-p1};
        while(bytes.size()-i>=16){
            for(auto& a:state){
                a=std::rotl(a+read_u32(bytes,i)*p2,13)*p1;
                i+=4;
            }
        }
        h=std::rotl(state[0],1)+std::rotl(state[1],7)+std::rotl(state[2],12)+std::rotl(state[3],18);
    }
    h+=static_cast<std::uint32_t>(bytes.size());
    while(bytes.size()-i>=4){ h=std::rotl(h+read_u32(bytes,i)*p3,17)*p4; i+=4; }
    while(i<bytes.size()){ h=std::rotl(h+bytes[i]*p5,11)*p1; ++i; }
    h=(h^(h>>15u))*p2;
    h=(h^(h>>13u))*p3;
    return h^(h>>16u);
}

struct FrameReader {
    std::span<const std::uint8_t> bytes;
    std::uint64_t file_offset=0;
    std::size_t pos=0;
    std::span<const std::uint8_t> take(std::size_t n) {
        if(pos>bytes.size() || n>bytes.size()-pos)
            fail(ErrorCode::truncated,file_offset+pos,"incomplete LZ4 frame");
        auto s=bytes.subspan(pos,n);
        pos+=n;
        return s;
    }
    std::uint8_t u8(){return take(1)[0];}
    std::uint32_t u32(){return read_u32(take(4));}
    std::uint64_t u64(){return read_u64(take(8));}
    [[nodiscard]] bool done() const noexcept{return pos==bytes.size();}
};

// LZ4 frame support for complete, non-dictionary PC BSA v105 entries. All copy
// operations are checked against the declared output size and block size; overlap
// copies use previously initialized output bytes only.
void decode_block(std::span<const std::uint8_t> src, Bytes& out, std::size_t max_block,
                  std::size_t expected,bool independent,std::uint64_t offset){
    std::size_t i=0, begin=out.size();
    auto remaining=[&](){return std::min(max_block-(out.size()-begin),expected-out.size());};
    auto length=[&](std::size_t base) {
        std::size_t value=base;
        if(base==15){
            for(;;){
                if(i==src.size()) fail(ErrorCode::truncated,offset+i,"LZ4 length extension is incomplete");
                auto extra=src[i++];
                if(value>expected || extra>expected-value)
                    fail(ErrorCode::limit,offset+i,"LZ4 length exceeds expected output");
                value+=extra;
                if(extra!=255) break;
            }
        }
        return value;
    };
    bool final_literals=false;
    while(i<src.size()){
        const auto token=src[i++];
        const std::size_t lit=length(token>>4u);
        if(lit>src.size()-i) fail(ErrorCode::truncated,offset+i,"LZ4 literal exceeds block");
        if(lit>remaining()) fail(ErrorCode::limit,offset+i,"LZ4 literals exceed output");
        out.insert(out.end(),src.begin()+static_cast<std::ptrdiff_t>(i),
                   src.begin()+static_cast<std::ptrdiff_t>(i+lit));
        i+=lit;
        if(i==src.size()){ final_literals=true; break; }
        if(src.size()-i<2) fail(ErrorCode::truncated,offset+i,"LZ4 match offset is incomplete");
        const auto dist=read_u16(src,i); i+=2;
        const auto available=independent?out.size()-begin:out.size();
        if(dist==0 || dist>available) fail(ErrorCode::malformed,offset+i-2,"invalid LZ4 match offset");
        const auto ml=length(token&15u);
        if(remaining()<4 || ml>remaining()-4) fail(ErrorCode::limit,offset+i,"LZ4 match exceeds output");
        for(std::size_t j=0;j<ml+4;++j){
            const auto v=out[out.size()-dist];
            out.push_back(v);
        }
    }
    if(!final_literals) fail(ErrorCode::malformed,offset+i,"LZ4 block lacks a final literal sequence");
}

Bytes decode_lz4_frame(std::span<const std::uint8_t> src,std::uint32_t expected,std::uint32_t cap,
                       std::uint64_t offset) {
    if(expected>cap) fail(ErrorCode::limit,offset,"LZ4 output would exceed configured limit");
    FrameReader in{src,offset};
    if(in.u32()!=0x184d2204u) fail(ErrorCode::unsupported,offset,"not a standard LZ4 frame");
    const auto flg=in.u8(),bd=in.u8();
    if((flg&0xc0u)!=0x40u || (flg&2u)!=0 || (bd&0x8fu)!=0)
        fail(ErrorCode::unsupported,offset+4,"unsupported LZ4 frame descriptor");
    const auto block_id=(bd>>4u)&7u;
    if(block_id<4) fail(ErrorCode::malformed,offset+5,"invalid LZ4 maximum block size");
    constexpr std::array<std::size_t,4> max_sizes{64u<<10u,256u<<10u,1u<<20u,4u<<20u};
    const auto max_block=max_sizes[block_id-4];
    if((flg&8u)!=0 && in.u64()!=expected)
        fail(ErrorCode::malformed,offset+6,"LZ4 declared size differs from BSA size");
    if((flg&1u)!=0) fail(ErrorCode::unsupported,offset+4,"LZ4 dictionary frames are not supported");
    const auto descriptor_end=in.pos;
    const auto expected_hc=static_cast<std::uint8_t>(checksum32(src.subspan(4,descriptor_end-4))>>8u);
    if(in.u8()!=expected_hc) fail(ErrorCode::malformed,offset+descriptor_end,"invalid LZ4 header checksum");
    Bytes out;
    out.reserve(expected);
    for(;;){
        const auto block_info=in.u32();
        if(block_info==0) break;
        const auto n=block_info&0x7fffffffu;
        if(n==0 || n>max_block) fail(ErrorCode::malformed,offset+in.pos-4,"invalid LZ4 block length");
        const auto block_offset=offset+in.pos;
        const auto block=in.take(n);
        if((flg&0x10u)!=0 && in.u32()!=checksum32(block))
            fail(ErrorCode::malformed,block_offset,"invalid LZ4 block checksum");
        if((block_info&0x80000000u)!=0){
            if(block.size()>expected-out.size()) fail(ErrorCode::limit,block_offset,"raw LZ4 block exceeds output");
            out.insert(out.end(),block.begin(),block.end());
        } else {
            decode_block(block,out,max_block,expected,(flg&0x20u)!=0,block_offset);
        }
    }
    if((flg&4u)!=0 && in.u32()!=checksum32(out))
        fail(ErrorCode::malformed,offset+in.pos-4,"invalid LZ4 content checksum");
    if(out.size()!=expected || !in.done()) fail(ErrorCode::malformed,offset+in.pos,"LZ4 stream size mismatch or trailing data");
    return out;
}

void parse_fields(RecordPayload& result,const Limits& limits,std::uint64_t where) {
    const auto src=std::span<const std::uint8_t>(result.bytes);
    std::size_t cursor=0;
    while(cursor<src.size()){
        if(result.fields.size()>=limits.max_subrecords)
            fail(ErrorCode::limit,where+cursor,"too many subrecords");
        if(src.size()-cursor<6) fail(ErrorCode::truncated,where+cursor,"incomplete subrecord header");
        auto tag=read_u32(src,cursor);
        std::uint32_t length=read_u16(src,cursor+4);
        cursor+=6;
        if(tag==fourcc("XXXX")){
            if(length!=4) fail(ErrorCode::malformed,where+cursor-6,"invalid extended subrecord marker");
            if(src.size()-cursor<10) fail(ErrorCode::truncated,where+cursor,"incomplete extended subrecord");
            length=read_u32(src,cursor);
            cursor+=4;
            tag=read_u32(src,cursor);
            if(tag==fourcc("XXXX")) fail(ErrorCode::malformed,where+cursor,"nested extended subrecord marker");
            cursor+=6; // Extended length overrides following uint16.
        }
        if(length>src.size()-cursor) fail(ErrorCode::truncated,where+cursor,"subrecord extends beyond record");
        if(cursor>std::numeric_limits<std::uint32_t>::max()) fail(ErrorCode::limit,where+cursor,"subrecord offset overflow");
        result.fields.push_back({tag,static_cast<std::uint32_t>(cursor),length});
        cursor+=length;
    }
}

RecordPayload payload_for(File& file,const Record& rec,const Limits& limits){
    if(rec.data_size>limits.max_record_bytes) fail(ErrorCode::limit,rec.offset,"record payload exceeds limit");
    RecordPayload result;
    auto raw=file.bytes(rec.payload_offset,rec.data_size);
    if(rec.compressed()){
        if(raw.size()<4) fail(ErrorCode::truncated,rec.payload_offset,"compressed record has no size prefix");
        result.bytes=decode_zlib(std::span<const std::uint8_t>(raw).subspan(4),read_u32(raw),limits.max_record_bytes,
                                 rec.payload_offset+4);
    }else result.bytes=std::move(raw);
    parse_fields(result,limits,rec.payload_offset);
    return result;
}

// PC TES4-family BSA filename hash. Canonical lowercase path with backslash
// separators, a packed low word from name endpoints/length, and a polynomial
// high word. This is used only when names are missing, never to override a
// full name resolved from the archive tables.
std::uint64_t bsa_hash(std::string_view stem,std::string_view extension={}) {
    if(stem.empty()) return 0;
    auto byte=[](char c){return static_cast<std::uint32_t>(static_cast<unsigned char>(c=='/'?'\\':c));};
    std::uint32_t low=byte(stem.back())|
        (static_cast<std::uint32_t>(stem.size())<<16u)|(byte(stem.front())<<24u);
    if(stem.size()>2) low|=byte(stem[stem.size()-2])<<8u;
    if(extension==".kf")low|=0x80u;
    else if(extension==".nif")low|=0x8000u;
    else if(extension==".dds")low|=0x8080u;
    else if(extension==".wav")low|=0x80000000u;
    auto polynomial=[&](std::string_view str){
        std::uint32_t h=0;
        for(char c:str)h=h*0x1003fu+byte(c);
        return h;
    };
    const auto middle=stem.size()>3?stem.substr(1,stem.size()-3):std::string_view{};
    const std::uint32_t high=polynomial(middle)+polynomial(extension);
    return (static_cast<std::uint64_t>(high)<<32u)|low;
}

std::pair<std::uint64_t,std::uint64_t> entry_hashes(const ArchiveEntry& entry){
    return {entry.folder_hash,entry.file_hash};
}

void require_zero_padding(std::span<const std::uint8_t> bytes,std::uint64_t offset,const char* context){
    if(std::any_of(bytes.begin(),bytes.end(),[](auto b){return b!=0;}))
        fail(ErrorCode::malformed,offset,context);
}

} // namespace

DataError::DataError(ErrorCode c,std::uint64_t offset,std::string msg)
    : std::runtime_error(std::move(msg)+" at byte "+std::to_string(offset)),code_(c),offset_(offset) {}

std::string tag_string(std::uint32_t tag){
    std::string s(4,' ');
    for(unsigned i=0;i<4;++i) s[i]=static_cast<char>((tag>>(8u*i))&0xffu);
    return s;
}

std::uint16_t read_u16(std::span<const std::uint8_t> s,std::size_t off){
    check_span(s.size(),off,2);
    return static_cast<std::uint16_t>(static_cast<std::uint16_t>(s[off])|
                                      (static_cast<std::uint16_t>(s[off+1])<<8u));
}
std::uint32_t read_u32(std::span<const std::uint8_t> s,std::size_t off){
    check_span(s.size(),off,4);
    std::uint32_t result=0;
    for(unsigned i=0;i<4;++i) result|=static_cast<std::uint32_t>(s[off+i])<<(8u*i);
    return result;
}
std::uint64_t read_u64(std::span<const std::uint8_t> s,std::size_t off){
    check_span(s.size(),off,8);
    std::uint64_t result=0;
    for(unsigned i=0;i<8;++i) result|=static_cast<std::uint64_t>(s[off+i])<<(8u*i);
    return result;
}
std::int32_t read_i32(std::span<const std::uint8_t> s,std::size_t off){return std::bit_cast<std::int32_t>(read_u32(s,off));}
float read_f32(std::span<const std::uint8_t> s,std::size_t off){return std::bit_cast<float>(read_u32(s,off));}

std::span<const std::uint8_t> RecordPayload::view(const Subrecord& sub) const {
    check_span(bytes.size(),sub.offset,sub.size);
    return std::span<const std::uint8_t>(bytes).subspan(sub.offset,sub.size);
}
const Subrecord* RecordPayload::find(std::uint32_t type) const noexcept {
    const auto it=std::find_if(fields.begin(),fields.end(),[type](const auto& field){return field.type==type;});
    return it==fields.end()?nullptr:&*it;
}

Plugin Plugin::open(const std::filesystem::path& path,const Limits& limits) {
    return open_source(path,limits,{});
}
Plugin Plugin::open_fd(int borrowed_fd,const std::filesystem::path& display_name,const Limits& limits) {
    return open_source(display_name,limits,retain_descriptor(borrowed_fd,display_name,limits));
}
const std::vector<Record>& Plugin::records() const noexcept {
    static const std::vector<Record> empty;
    return index_?index_->records:empty;
}
const std::vector<Group>& Plugin::groups() const noexcept {
    static const std::vector<Group> empty;
    return index_?index_->groups:empty;
}
const PluginHeader& Plugin::header() const noexcept {
    static const PluginHeader empty;
    return index_?index_->header:empty;
}
std::uint64_t Plugin::metadata_bytes() const noexcept {
    if(!index_)return 0;
    std::uint64_t bytes=sizeof(detail::PluginIndex)+sizeof(Plugin)+
        static_cast<std::uint64_t>(records().capacity())*sizeof(Record)+
        static_cast<std::uint64_t>(groups().capacity())*sizeof(Group)+
        static_cast<std::uint64_t>(header().masters.capacity())*sizeof(std::string);
    for(const auto& master:header().masters)bytes+=master.capacity()+1ull;
    return bytes+static_cast<std::uint64_t>(path_.native().capacity()+1)*sizeof(std::filesystem::path::value_type);
}

Plugin Plugin::open_source(const std::filesystem::path& path,const Limits& limits,
                           std::shared_ptr<const detail::FileDescriptor> descriptor) {
    File file(path,limits,descriptor);
    Plugin plugin;
    auto index=std::make_shared<detail::PluginIndex>();
    plugin.path_=path; plugin.descriptor_=std::move(descriptor); plugin.limits_=limits; plugin.file_size_=file.size();
    if(file.size()<24) fail(ErrorCode::truncated,0,"plugin lacks its first TES4 header and subrecord signature");
    const auto first=file.fixed<20>(0);
    if(read_u32(first)!=fourcc("TES4")) fail(ErrorCode::unsupported,0,"plugin does not begin with TES4");
    if(read_u32(first,8)&compressed_record) fail(ErrorCode::unsupported,0,"compressed TES4 file header is not supported");
    const bool classic=read_u32(file.fixed<4>(20))==fourcc("HEDR");
    const bool later=file.size()>=28 && read_u32(file.fixed<4>(24))==fourcc("HEDR");
    if(classic && later) fail(ErrorCode::malformed,20,"ambiguous TES4 record framing");
    if(!classic && !later){
        if(file.size()<28) fail(ErrorCode::truncated,20,"incomplete TES4 framing signature");
        fail(ErrorCode::malformed,20,"missing first TES4 HEDR signature at offset 20 or 24");
    }
    index->header.format=classic?PluginFormat::Oblivion:PluginFormat::SkyrimFamily;
    const auto header_size=index->header.header_size();
    std::uint64_t cursor=0, budget=0;
    struct Scope {std::uint64_t end;std::uint32_t index;};
    std::vector<Scope> stack;
    while(cursor<file.size()){
        while(!stack.empty() && cursor==stack.back().end) stack.pop_back();
        const auto end=stack.empty()?file.size():stack.back().end;
        const auto parent=stack.empty()?no_group:stack.back().index;
        check_range(end,cursor,header_size,"incomplete record or group header");
        std::array<std::uint8_t,24> h{};
        file.read_into(cursor,std::span(h).first(header_size));
        const auto type=read_u32(h),size=read_u32(h,4);
        if(cursor==0 && type!=fourcc("TES4")) fail(ErrorCode::unsupported,0,"plugin does not begin with TES4");
        if(type==fourcc("GRUP")){
            if(size<header_size) fail(ErrorCode::malformed,cursor,"group size is smaller than its header");
            check_range(end,cursor,size,"group extends beyond its parent");
            if(stack.size()>=limits.max_depth) fail(ErrorCode::limit,cursor,"group nesting exceeds limit");
            if(index->groups.size()>=limits.max_groups || index->groups.size()>=no_group)
                fail(ErrorCode::limit,cursor,"too many groups");
            add_budget(budget,sizeof(Group),limits,cursor);
            const auto group_index=static_cast<std::uint32_t>(index->groups.size());
            index->groups.push_back({read_u32(h,8),size,parent,read_i32(h,12),
                                      read_u32(h,16),read_u32(h,20),cursor});
            stack.push_back({cursor+size,group_index});
            cursor+=header_size;
        }else{
            if(type==fourcc("TES4") && cursor!=0) fail(ErrorCode::malformed,cursor,"additional TES4 header");
            if(size>limits.max_record_bytes) fail(ErrorCode::limit,cursor,"record exceeds payload limit");
            check_range(end,cursor+header_size,size,"record payload extends beyond its parent");
            if(index->records.size()>=limits.max_records) fail(ErrorCode::limit,cursor,"too many records");
            add_budget(budget,sizeof(Record),limits,cursor);
            index->records.push_back({type,read_u32(h,8),read_u32(h,12),size,read_u32(h,16),
                                      read_u16(h,20),read_u16(h,22),cursor,cursor+header_size,parent});
            cursor+=header_size+static_cast<std::uint64_t>(size);
        }
    }
    while(!stack.empty() && cursor==stack.back().end) stack.pop_back();
    if(!stack.empty()) fail(ErrorCode::truncated,cursor,"plugin ended inside a group");
    if(index->records.empty() || index->records.front().type!=fourcc("TES4"))
        fail(ErrorCode::malformed,0,"missing TES4 header");
    index->header.flags=index->records.front().flags;
    const auto hdr=payload_for(file,index->records.front(),limits);
    for(const auto& field:hdr.fields){
        const auto value=hdr.view(field);
        if(field.type==fourcc("HEDR")){
            if(index->header.has_hedr || value.size()<12)
                fail(ErrorCode::malformed,field.offset,"invalid or duplicate HEDR");
            index->header.version=read_f32(value);
            if(!std::isfinite(index->header.version) || index->header.version<=0)
                fail(ErrorCode::malformed,field.offset,"invalid plugin header version");
            index->header.declared_record_count=read_u32(value,4);
            index->header.next_object_id=read_u32(value,8);
            index->header.has_hedr=true;
        }else if(field.type==fourcc("MAST")){
            if(value.size()>limits.max_name_bytes+1ull) fail(ErrorCode::limit,field.offset,"master name too long");
            auto name=nul_name(value,field.offset);
            if(name.find_first_of("/\\")!=std::string::npos)
                fail(ErrorCode::malformed,field.offset,"master name must be a basename");
            (void)normalize_asset_path(name); // verify relative safe name, preserve original case
            add_budget(budget,sizeof(std::string)+name.size()+1,limits,field.offset);
            index->header.masters.push_back(std::move(name));
        }
    }
    if(!index->header.has_hedr) fail(ErrorCode::malformed,0,"missing TES4 HEDR subrecord");
    plugin.index_=std::move(index);
    return plugin;
}

RecordPayload Plugin::read_record(std::size_t index) const {
    if(index>=records().size()) fail(ErrorCode::missing,0,"record ordinal not found");
    File file(path_,limits_,descriptor_);
    if(file.size()!=file_size_) fail(ErrorCode::changed,0,"plugin size changed after indexing; reopen it");
    const auto& rec=records()[index];
    std::array<std::uint8_t,24> h{};
    file.read_into(rec.offset,std::span(h).first(header().header_size()));
    if(read_u32(h)!=rec.type || read_u32(h,4)!=rec.data_size || read_u32(h,8)!=rec.flags ||
       read_u32(h,12)!=rec.form_id || read_u32(h,16)!=rec.version_control ||
       read_u16(h,20)!=rec.form_version || read_u16(h,22)!=rec.unknown)
        fail(ErrorCode::changed,rec.offset,"record header changed after indexing");
    return payload_for(file,rec,limits_);
}

std::string normalize_asset_path(std::string_view path) {
    if(path.empty()) fail(ErrorCode::malformed,0,"empty asset path");
    if(path.size()>4096) fail(ErrorCode::limit,0,"asset path exceeds normalization limit");
    std::string out;
    out.reserve(path.size());
    std::size_t component=0;
    auto check_component=[&](){
        const auto piece=std::string_view(out).substr(component);
        if(piece.empty() || piece=="." || piece==".." || piece.back()=='.' || piece.back()==' ')
            fail(ErrorCode::malformed,component,"invalid relative asset path component");
    };
    for(const auto c:path){
        const auto u=static_cast<unsigned char>(c);
        if(c=='/' || c=='\\'){
            check_component();
            out.push_back('/');
            component=out.size();
        }else{
            if(u<0x20u || u==0x7fu || c==':')
                fail(ErrorCode::malformed,out.size(),"invalid character in asset path");
            out.push_back(c>='A'&&c<='Z'?static_cast<char>(c-'A'+'a'):c);
        }
    }
    check_component();
    return out;
}

BsaArchive BsaArchive::open(const std::filesystem::path& path,const Limits& limits) {
    return open_source(path,limits,{});
}
BsaArchive BsaArchive::open_fd(int borrowed_fd,const std::filesystem::path& display_name,const Limits& limits) {
    return open_source(display_name,limits,retain_descriptor(borrowed_fd,display_name,limits));
}
BsaArchive BsaArchive::open_source(const std::filesystem::path& path,const Limits& limits,
                                 std::shared_ptr<const detail::FileDescriptor> descriptor) {
    File file(path,limits,descriptor);
    BsaArchive arc;
    arc.path_=path;arc.descriptor_=std::move(descriptor);arc.limits_=limits;arc.file_size_=file.size();
    const auto head=file.fixed<36>(0);
    if(read_u32(head)!=0x00415342u) fail(ErrorCode::unsupported,0,"not a BSA archive");
    auto& header=arc.header_;
    header.version=read_u32(head,4);
    if(header.version!=103 && header.version!=104 && header.version!=105)
        fail(ErrorCode::unsupported,4,"only PC BSA 103/104/105 are supported");
    const auto folders_offset=read_u32(head,8);
    header.flags=read_u32(head,12);
    if((header.flags&0x40u)!=0) fail(ErrorCode::unsupported,12,"Xbox archive layout is unsupported");
    header.folder_count=read_u32(head,16);
    header.file_count=read_u32(head,20);
    header.folder_names_length=read_u32(head,24);
    header.file_names_length=read_u32(head,28);
    header.content_flags=read_u32(head,32);
    if(folders_offset<36) fail(ErrorCode::malformed,8,"folder table overlaps header");
    if(header.folder_count>limits.max_archive_folders || header.file_count>limits.max_archive_entries)
        fail(ErrorCode::limit,16,"archive contains too many folders or files");
    const bool folders_named=(header.flags&1u)!=0, files_named=(header.flags&2u)!=0;
    if((!folders_named && header.folder_names_length!=0) || (!files_named && header.file_names_length!=0))
        fail(ErrorCode::malformed,24,"archive name length does not match flags");
    const std::uint64_t folder_rec_size=header.version==105?24:16;
    const auto table_bytes=folder_rec_size*header.folder_count;
    check_range(file.size(),folders_offset,table_bytes,"incomplete folder table");
    const auto table_end=folders_offset+table_bytes;
    const std::uint64_t min_block_bytes=16ull*header.file_count+
        (folders_named?static_cast<std::uint64_t>(header.folder_count)+header.folder_names_length:0ull)+
        header.file_names_length;
    check_range(file.size(),table_end,min_block_bytes,"incomplete BSA file/name tables");
    struct Folder {
        std::uint64_t hash=0,offset=0;
        std::uint32_t count=0;
        std::string name;
    };
    std::uint64_t budget=0;
    add_budget(budget,static_cast<std::uint64_t>(sizeof(Folder))*header.folder_count,limits,folders_offset);
    add_budget(budget,static_cast<std::uint64_t>(sizeof(ArchiveEntry))*header.file_count,limits,folders_offset);
    add_budget(budget,header.folder_names_length,limits,folders_offset);
    add_budget(budget,header.file_names_length,limits,folders_offset);
    std::vector<Folder> folders;
    folders.reserve(header.folder_count);
    std::uint64_t files_counted=0;
    for(std::uint32_t i=0;i<header.folder_count;++i){
        const auto off=folders_offset+folder_rec_size*i;
        const auto fr=file.bytes(off,static_cast<std::size_t>(folder_rec_size));
        Folder f{read_u64(fr),header.version==105?read_u64(fr,16):read_u32(fr,12),read_u32(fr,8),{}};
        if(f.count>header.file_count-files_counted)
            fail(ErrorCode::malformed,off,"folder contains more entries than declared");
        files_counted+=f.count;
        if(f.offset!=0 && (f.offset<table_end || f.offset>file.size()))
            fail(ErrorCode::malformed,off,"folder offset is outside archive metadata/data");
        folders.push_back(std::move(f));
    }
    if(files_counted!=header.file_count) fail(ErrorCode::malformed,folders_offset,"folder file counts do not match header");
    auto cursor=table_end;
    std::uint64_t folder_names_used=0;
    arc.entries_.reserve(header.file_count);
    for(auto& folder:folders){
        if(folder.offset!=cursor+header.file_names_length && folder.offset!=cursor)
            header.noncanonical_folder_offsets=true;
        if(folders_named){
            const auto n=file.fixed<1>(cursor)[0];
            ++cursor;
            if(n>limits.max_name_bytes+1ull || n>header.folder_names_length-folder_names_used)
                fail(ErrorCode::malformed,cursor,"folder name length exceeds declared bounds");
            if(n!=0){
                folder.name=nul_name(file.bytes(cursor,n),cursor,true);
                cursor+=n;
                folder_names_used+=n;
                if(!folder.name.empty()) folder.name=normalize_asset_path(folder.name);
            }
        }
        for(std::uint32_t j=0;j<folder.count;++j){
            const auto fr=file.fixed<16>(cursor);
            const auto file_hash=read_u64(fr);
            const auto stored=read_u32(fr,8),data_offset=read_u32(fr,12);
            const bool toggled=(stored&0x40000000u)!=0;
            const auto stored_size=stored&~0x40000000u;
            const bool is_compressed=header.compressed_by_default()!=toggled;
            check_range(file.size(),data_offset,stored_size,"archive file payload out of bounds");
            arc.entries_.push_back({{},folder.hash,file_hash,stored_size,data_offset,is_compressed});
            cursor+=16;
        }
    }
    const auto unused_folder_names=static_cast<std::size_t>(header.folder_names_length-folder_names_used);
    if(unused_folder_names!=0){
        require_zero_padding(file.bytes(cursor,unused_folder_names),cursor,"nonzero trailing folder name bytes");
        cursor+=unused_folder_names;
    }
    check_range(file.size(),cursor,header.file_names_length,"incomplete BSA filename table");
    const auto name_table_end=cursor+header.file_names_length;
    if(files_named){
        auto names=file.bytes(cursor,header.file_names_length);
        std::size_t npos=0, entry_index=0;
        for(const auto& folder:folders){
            for(std::uint32_t j=0;j<folder.count;++j,++entry_index){
                const auto begin=npos;
                while(npos<names.size() && names[npos]!=0){
                    ++npos;
                    if(npos-begin>limits.max_name_bytes) fail(ErrorCode::limit,cursor+begin,"file name exceeds limit");
                }
                if(npos==names.size()) fail(ErrorCode::truncated,cursor+begin,"unterminated filename table entry");
                const auto n=nul_name(std::span<const std::uint8_t>(names).subspan(begin,npos-begin+1),cursor+begin);
                ++npos;
                if(n.find_first_of("/\\")!=std::string::npos)
                    fail(ErrorCode::malformed,cursor+begin,"file name must be a basename");
                auto basename=normalize_asset_path(n);
                if(folders_named || folder.hash==0){
                    std::string full=folder.name.empty()?std::move(basename):folder.name+"/"+basename;
                    if(full.size()>limits.max_name_bytes) fail(ErrorCode::limit,cursor+begin,"full path exceeds limit");
                    add_budget(budget,full.size()+1+sizeof(std::size_t),limits,cursor+begin);
                    arc.entries_[entry_index].path=std::move(full);
                    arc.named_.push_back(entry_index);
                }
            }
        }
        require_zero_padding(std::span<const std::uint8_t>(names).subspan(npos),
                             cursor+npos,"extra nonzero filename table bytes");
    }
    for(const auto& entry:arc.entries_){
        if(entry.data_offset<name_table_end)
            fail(ErrorCode::malformed,entry.data_offset,"archive data overlaps metadata");
        if(entry.compressed && entry.stored_size<4)
            fail(ErrorCode::malformed,entry.data_offset,"compressed archive file lacks size prefix");
        if(header.embedded_names() && entry.stored_size<1)
            fail(ErrorCode::malformed,entry.data_offset,"embedded-name file lacks name prefix");
    }
    for(std::size_t i=0;i<arc.entries_.size();++i){
        if(arc.entries_[i].path.empty()){
            add_budget(budget,sizeof(std::size_t),limits,name_table_end);
            arc.hashed_.push_back(i);
        }
    }
    std::sort(arc.hashed_.begin(),arc.hashed_.end(),[&](auto a,auto b){return entry_hashes(arc.entries_[a])<entry_hashes(arc.entries_[b]);});
    std::sort(arc.named_.begin(),arc.named_.end(),[&](auto a,auto b){return arc.entries_[a].path<arc.entries_[b].path;});
    for(std::size_t i=1;i<arc.named_.size();++i)
        if(arc.entries_[arc.named_[i-1]].path==arc.entries_[arc.named_[i]].path)
            fail(ErrorCode::malformed,name_table_end,"duplicate normalized asset path");
    return arc;
}

std::optional<std::size_t> BsaArchive::find(std::string_view relative_path) const {
    const auto normalized=normalize_asset_path(relative_path);
    auto it=std::lower_bound(named_.begin(),named_.end(),normalized,
                             [&](std::size_t i,const std::string& p){return entries_[i].path<p;});
    if(it!=named_.end() && entries_[*it].path==normalized) return *it;
    if(hashed_.empty()) return {};
    const auto slash=normalized.find_last_of('/');
    const auto sv=std::string_view(normalized);
    const auto folder=slash==std::string::npos?std::string_view{}:sv.substr(0,slash);
    const auto file=slash==std::string::npos?sv:sv.substr(slash+1);
    const auto dot=file.find_last_of('.');
    const auto stem=dot==std::string::npos?file:file.substr(0,dot);
    const auto ext=dot==std::string::npos?std::string_view{}:file.substr(dot);
    // Name lengths are byte-sized in the legacy BSA hash representation.
    if(folder.size()>255 || stem.empty() || stem.size()>255) return {};
    const auto key=std::pair{bsa_hash(folder),bsa_hash(stem,ext)};
    auto hit=std::lower_bound(hashed_.begin(),hashed_.end(),key,
                              [&](std::size_t i,const auto& h){return entry_hashes(entries_[i])<h;});
    if(hit==hashed_.end() || entry_hashes(entries_[*hit])!=key) return {};
    auto next=hit+1;
    if(next!=hashed_.end() && entry_hashes(entries_[*next])==key)
        fail(ErrorCode::malformed,entries_[*hit].data_offset,"ambiguous unnamed BSA hash collision");
    return *hit;
}

std::uint64_t BsaArchive::metadata_bytes() const noexcept {
    std::uint64_t bytes=sizeof(BsaArchive)+static_cast<std::uint64_t>(entries_.capacity())*sizeof(ArchiveEntry)+
        (static_cast<std::uint64_t>(named_.capacity())+hashed_.capacity())*sizeof(std::size_t);
    for(const auto& entry:entries_)bytes+=entry.path.capacity()+1ull;
    return bytes+static_cast<std::uint64_t>(path_.native().capacity()+1)*sizeof(std::filesystem::path::value_type);
}

Bytes BsaArchive::read(std::size_t index) const {
    if(index>=entries_.size()) fail(ErrorCode::missing,0,"archive entry not found");
    const auto& entry=entries_[index];
    if(entry.stored_size>limits_.max_entry_bytes)
        fail(ErrorCode::limit,entry.data_offset,"stored archive entry exceeds read limit");
    File file(path_,limits_,descriptor_);
    if(file.size()!=file_size_) fail(ErrorCode::changed,0,"archive size changed after indexing; reopen it");
    const auto top=file.fixed<16>(0);
    if(read_u32(top)!=0x00415342u||read_u32(top,4)!=header_.version||read_u32(top,12)!=header_.flags)
        fail(ErrorCode::changed,0,"archive header changed after indexing");
    auto data=file.bytes(entry.data_offset,entry.stored_size);
    if(!entry.compressed && !header_.embedded_names()) return data;
    std::span<const std::uint8_t> payload(data);
    auto offset=static_cast<std::uint64_t>(entry.data_offset);
    if(header_.embedded_names()){
        if(payload.empty()) fail(ErrorCode::truncated,offset,"missing embedded filename");
        const auto name_bytes=static_cast<std::size_t>(payload[0]);
        if(name_bytes>payload.size()-1 || name_bytes>limits_.max_name_bytes)
            fail(ErrorCode::truncated,offset,"embedded filename extends beyond payload");
        // Some packers include a terminal NUL in the length. Validate if given,
        // never use the embedded path to write files or redirect the lookup.
        auto name=payload.subspan(1,name_bytes);
        if(!name.empty() && name.back()==0) name=name.first(name.size()-1);
        if(!name.empty()) (void)normalize_asset_path(std::string_view(reinterpret_cast<const char*>(name.data()),name.size()));
        offset+=1+name_bytes;
        payload=payload.subspan(1+name_bytes);
    }
    if(!entry.compressed) return Bytes(payload.begin(),payload.end());
    if(payload.size()<4) fail(ErrorCode::truncated,offset,"missing uncompressed archive file length");
    const auto expected=read_u32(payload);
    return header_.version!=105 ? decode_zlib(payload.subspan(4),expected,limits_.max_entry_bytes,offset+4)
                                : decode_lz4_frame(payload.subspan(4),expected,limits_.max_entry_bytes,offset+4);
}

Bytes BsaArchive::read(std::string_view path) const {
    const auto index=find(path);
    if(!index) fail(ErrorCode::missing,0,"archive asset not found");
    return read(*index);
}

namespace fixtures {
Bytes make_test_archive(const std::vector<ArchiveFile>& files, std::uint32_t version,
                        const Limits& limits) {
    if(version!=103 && version!=104 && version!=105)
        fail(ErrorCode::unsupported,0,"fixture requires BSA 103/104/105");
    constexpr std::uint64_t output_cap=256ull*1024*1024;
    constexpr std::uint64_t narrow_max=std::numeric_limits<std::uint32_t>::max();
    const auto byte_cap=std::min({output_cap,limits.max_file_size,narrow_max});
    if(files.size()>limits.max_archive_entries || files.size()>narrow_max)
        fail(ErrorCode::limit,0,"fixture contains too many entries");
    struct Member {
        std::string folder, name;
        std::uint64_t folder_hash=0, file_hash=0;
        const Bytes* bytes=nullptr;
    };
    struct Folder {
        std::size_t first=0, count=0;
    };
    std::uint64_t budget=0, file_names_length=0, folder_names_length=0, payload_bytes=0;
    add_budget(budget,static_cast<std::uint64_t>(files.size())*sizeof(Member),limits,0);
    std::vector<Member> members;
    members.reserve(files.size());
    std::uint32_t content_flags=0;
    for(const auto& file:files) {
        if(file.path.size()>limits.max_name_bytes)
            fail(ErrorCode::limit,0,"fixture full path exceeds limit");
        if(file.bytes.size()>limits.max_entry_bytes || file.bytes.size()>=0x40000000ull)
            fail(ErrorCode::limit,0,"fixture entry exceeds storage limit");
        if(payload_bytes>byte_cap || file.bytes.size()>byte_cap-payload_bytes)
            fail(ErrorCode::limit,0,"fixture payload exceeds total byte cap");
        payload_bytes+=file.bytes.size();
        auto path=normalize_asset_path(file.path);
        const auto slash=path.find_last_of('/');
        std::string folder=slash==std::string::npos?std::string{}:path.substr(0,slash);
        std::string name=slash==std::string::npos?std::move(path):path.substr(slash+1);
        const auto dot=name.find_last_of('.');
        const auto sv=std::string_view(name);
        const auto stem=dot==std::string::npos?sv:sv.substr(0,dot);
        const auto ext=dot==std::string::npos?std::string_view{}:sv.substr(dot);
        if(folder.size()>254 || stem.size()>255)
            fail(ErrorCode::limit,0,"fixture BSA folder/stem exceeds byte-sized representation");
        if(stem.empty()) fail(ErrorCode::malformed,0,"fixture file must have a nonempty stem");
        if(ext==".nif") content_flags|=1u;
        else if(ext==".dds") content_flags|=2u;
        else content_flags|=0x100u;
        add_budget(budget,folder.size()+1ull+name.size()+1ull,limits,0);
        file_names_length+=name.size()+1ull;
        const auto fh=bsa_hash(folder);
        const auto nh=bsa_hash(stem,ext);
        members.push_back({std::move(folder),std::move(name),fh,nh,&file.bytes});
    }
    std::sort(members.begin(),members.end(),[](const auto& a,const auto& b){
        return std::tie(a.folder_hash,a.folder,a.file_hash,a.name)<
               std::tie(b.folder_hash,b.folder,b.file_hash,b.name);
    });
    std::vector<Folder> folders;
    for(std::size_t first=0;first<members.size();) {
        const auto& folder=members[first];
        std::size_t next=first+1;
        while(next<members.size() && members[next].folder_hash==folder.folder_hash){
            if(members[next].folder!=folder.folder)
                fail(ErrorCode::malformed,0,"fixture BSA folder hash collision");
            if(members[next].file_hash==members[next-1].file_hash)
                fail(ErrorCode::malformed,0,"fixture duplicate file path or basename hash collision");
            ++next;
        }
        if(folders.size()>=limits.max_archive_folders)
            fail(ErrorCode::limit,0,"fixture contains too many folders");
        add_budget(budget,sizeof(Folder),limits,0);
        folders.push_back({first,next-first});
        folder_names_length+=folder.folder.size()+1ull;
        first=next;
    }
    const std::uint64_t folder_rec_size=version==105?24:16;
    const auto metadata_bytes=36ull+folder_rec_size*folders.size()+folders.size()+folder_names_length+
                              16ull*members.size()+file_names_length;
    add_budget(budget,metadata_bytes,limits,0);
    if(metadata_bytes>byte_cap || payload_bytes>byte_cap-metadata_bytes)
        fail(ErrorCode::limit,0,"fixture archive exceeds total byte cap");

    // All lengths and offsets have been validated as fitting uint32 before emission.
    const auto narrow=[](std::uint64_t v){return static_cast<std::uint32_t>(v);};
    Bytes b;
    b.reserve(static_cast<std::size_t>(metadata_bytes+payload_bytes));
    put_text(b,"BSA",true);put_u32(b,version);put_u32(b,36);put_u32(b,3);
    put_u32(b,narrow(folders.size()));put_u32(b,narrow(members.size()));
    put_u32(b,narrow(folder_names_length));put_u32(b,narrow(file_names_length));put_u32(b,content_flags);
    std::uint64_t block_offset=36ull+folder_rec_size*folders.size();
    for(const auto& group:folders) {
        const auto& folder=members[group.first];
        put_u64(b,folder.folder_hash);put_u32(b,narrow(group.count));
        // PC BSAs encode folder-block position plus the full filename-table length.
        if(version==105){put_u32(b,0);put_u64(b,block_offset+file_names_length);}
        else put_u32(b,narrow(block_offset+file_names_length));
        block_offset+=1ull+folder.folder.size()+1ull+16ull*group.count;
    }
    auto data_offset=metadata_bytes;
    for(const auto& group:folders) {
        const auto& folder=members[group.first].folder;
        put_u8(b,static_cast<std::uint8_t>(folder.size()+1));
        for(char c:folder) put_u8(b,static_cast<std::uint8_t>(c=='/'?'\\':c));
        put_u8(b,0);
        for(std::size_t j=group.first;j<group.first+group.count;++j) {
            const auto& member=members[j];
            put_u64(b,member.file_hash);put_u32(b,narrow(member.bytes->size()));
            put_u32(b,narrow(data_offset));data_offset+=member.bytes->size();
        }
    }
    for(const auto& member:members) put_text(b,member.name,true);
    for(const auto& member:members) put_bytes(b,*member.bytes);
    return b;
}
} // namespace fixtures

} // namespace sky::data
