#include "sky/zip_import.hpp"
#include "sky/data.hpp"
#include <algorithm>
#include <array>
#include <cerrno>
#include <chrono>
#include <cstdlib>
#include <cstring>
#include <limits>
#include <memory>
#include <span>
#include <stdexcept>
#include <vector>
#include <zlib.h>
#if defined(__unix__) || defined(__ANDROID__) || defined(__APPLE__)
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#define SKY_ZIP_POSIX 1
#else
#define SKY_ZIP_POSIX 0
#endif

namespace sky::zipimport {
namespace fs=std::filesystem;
using data::Bytes;
using data::read_u16;
using data::read_u32;
using data::read_u64;
using data::ErrorCode;
namespace {
[[noreturn]] void fail(ErrorCode c,std::uint64_t off,const std::string& msg){throw data::DataError(c,off,"ZIP import: "+msg);}
void range(std::uint64_t end,std::uint64_t off,std::uint64_t n,const char* msg){
    if(off>end||n>end-off)fail(ErrorCode::truncated,off,msg);
}
void cancel(const CancelCallback& cb){if(cb&&cb())fail(ErrorCode::io,0,"cancelled");}
#if SKY_ZIP_POSIX
struct Fd{
    int n=-1;
    Fd()=default; explicit Fd(int f):n(f){}
    Fd(const Fd&)=delete;Fd& operator=(const Fd&)=delete;
    ~Fd(){if(n>=0)(void)::close(n);}
    void finish(){const int f=n;n=-1;if(::close(f)!=0)fail(ErrorCode::io,0,"file close failed");}
};
class Reader{
    Fd fd_;
    struct stat start_{};
public:
    std::uint64_t size=0;
    Reader(int borrowed,const Limits& limits){
        do{fd_.n=::fcntl(borrowed,F_DUPFD_CLOEXEC,0);}while(fd_.n<0&&errno==EINTR);
        if(fd_.n<0)fail(ErrorCode::io,0,"cannot retain selected descriptor");
        const auto flags=::fcntl(fd_.n,F_GETFL);
        if(flags<0||(flags&O_ACCMODE)==O_WRONLY)fail(ErrorCode::io,0,"selected descriptor is not readable");
#ifdef O_PATH
        if(flags&O_PATH)fail(ErrorCode::io,0,"selected descriptor is not readable");
#endif
        if(::fstat(fd_.n,&start_)!=0||!S_ISREG(start_.st_mode)||start_.st_size<0)
            fail(ErrorCode::unsupported,0,"selected ZIP must be a seekable regular file with known length");
        size=static_cast<std::uint64_t>(start_.st_size);
        if(size>limits.max_zip_bytes)fail(ErrorCode::limit,0,"archive exceeds maximum size");
    }
    void read(std::uint64_t off,std::span<std::uint8_t> out)const{
        range(size,off,out.size(),"read outside ZIP");
        if(off>static_cast<std::uint64_t>(std::numeric_limits<off_t>::max())||
           out.size()>static_cast<std::uint64_t>(std::numeric_limits<off_t>::max())-off)
            fail(ErrorCode::limit,off,"file offset exceeds descriptor representation");
        std::size_t done=0;
        while(done<out.size()){
            const auto n=std::min(out.size()-done,static_cast<std::size_t>(std::numeric_limits<ssize_t>::max()));
            ssize_t r;
            do{r=::pread(fd_.n,out.data()+done,n,static_cast<off_t>(off+done));}while(r<0&&errno==EINTR);
            if(r<0)fail(ErrorCode::io,off+done,"selected ZIP descriptor read failed");
            if(r==0)fail(ErrorCode::truncated,off+done,"selected ZIP ended during read");
            done+=static_cast<std::size_t>(r);
        }
    }
    template<std::size_t N>std::array<std::uint8_t,N> fixed(std::uint64_t off)const{
        std::array<std::uint8_t,N> b{};read(off,b);return b;
    }
    Bytes bytes(std::uint64_t off,std::size_t n)const{range(size,off,n,"read outside ZIP");Bytes b(n);read(off,b);return b;}
    void check_unchanged()const{
        struct stat now{};
        if(::fstat(fd_.n,&now)!=0||now.st_size!=start_.st_size||now.st_ino!=start_.st_ino||now.st_dev!=start_.st_dev||
           now.st_mtime!=start_.st_mtime||now.st_ctime!=start_.st_ctime)
            fail(ErrorCode::changed,0,"selected archive changed during import");
    }
};
struct Directory{std::uint64_t offset=0,size=0,count=0;};
Directory directory_for(const Reader& f){
    // Detect common mistaken archive formats before attempting ZIP parsing.
    // These are diagnostics only: never unpack, reconstruct, or convert them.
    const auto prefix=f.bytes(0,static_cast<std::size_t>(std::min<std::uint64_t>(f.size,8)));
    constexpr std::array<std::uint8_t,7> rar4{0x52,0x61,0x72,0x21,0x1a,0x07,0x00};
    constexpr std::array<std::uint8_t,8> rar5{0x52,0x61,0x72,0x21,0x1a,0x07,0x01,0x00};
    constexpr std::array<std::uint8_t,6> seven_zip{0x37,0x7a,0xbc,0xaf,0x27,0x1c};
    const auto starts=[&](auto& signature){return prefix.size()>=signature.size()&&std::equal(signature.begin(),signature.end(),prefix.begin());};
    if(starts(rar4)||starts(rar5))fail(ErrorCode::unsupported,0,"RAR archive detected; only a complete standalone ZIP is supported");
    if(starts(seven_zip))fail(ErrorCode::unsupported,0,"7z archive detected; only a complete standalone ZIP is supported");
    const auto magic=prefix.size()>=4?read_u32(prefix):0u;
    if(magic==0x08074b50u||magic==0x30304b50u)
        fail(ErrorCode::unsupported,0,"split ZIP part detected; supply one complete standalone ZIP, not individual volumes");
    const bool zip_start=magic==0x04034b50u||magic==0x06054b50u||magic==0x02014b50u||
                         magic==0x06064b50u||magic==0x07064b50u;
    const auto incomplete="ZIP end record missing: archive is incomplete, damaged, or a split volume; supply one complete standalone ZIP";
    if(f.size<22)fail(ErrorCode::truncated,0,zip_start?incomplete:"file is empty or too short to contain a complete ZIP archive");
    const auto tail_size=static_cast<std::size_t>(std::min<std::uint64_t>(f.size,65557));
    const auto base=f.size-tail_size;const auto tail=f.bytes(base,tail_size);
    std::size_t p=tail.size()-22;bool found=false;
    for(;;){
        if(read_u32(tail,p)==0x06054b50u&&p+22ull+read_u16(tail,p+20)==tail.size()){found=true;break;}
        if(p==0)break;
        --p;
    }
    if(!found){
        if(zip_start)fail(ErrorCode::malformed,base,incomplete);
        fail(ErrorCode::unsupported,0,"unrecognized archive format or missing ZIP end record; supply one complete ZIP (not RAR, 7z or split volumes)");
    }
    const auto eoff=base+p;
    const auto disk=read_u16(tail,p+4),cd_disk=read_u16(tail,p+6),on_disk=read_u16(tail,p+8),count=read_u16(tail,p+10);
    const auto csize=read_u32(tail,p+12),off=read_u32(tail,p+16);
    if(disk!=0||cd_disk!=0)fail(ErrorCode::unsupported,eoff,"split or multidisk ZIP is unsupported");
    if(on_disk!=count)fail(ErrorCode::malformed,eoff,"inconsistent directory counts");
    const bool saturated=count==0xffffu||csize==0xffffffffu||off==0xffffffffu;
    Directory d{off,csize,count};std::uint64_t directory_end=eoff;
    if(eoff>=20){
        const auto loc=f.fixed<20>(eoff-20);
        if(read_u32(loc)==0x07064b50u){
            if(read_u32(loc,4)!=0||read_u32(loc,16)!=1)fail(ErrorCode::unsupported,eoff-20,"split ZIP64 is unsupported");
            const auto zoff=read_u64(loc,8);
            range(eoff-20,zoff,56,"truncated ZIP64 end record");
            const auto z=f.fixed<56>(zoff);
            const auto zsize=read_u64(z,4);
            if(read_u32(z)!=0x06064b50u||zsize<44||zsize!=eoff-20-zoff-12)
                fail(ErrorCode::malformed,zoff,"invalid ZIP64 end record");
            if(read_u32(z,16)!=0||read_u32(z,20)!=0)fail(ErrorCode::unsupported,zoff,"split ZIP64 is unsupported");
            const auto zcount=read_u64(z,32),zsize_cd=read_u64(z,40),zoffset=read_u64(z,48);
            if(read_u64(z,24)!=zcount||(count!=0xffffu&&count!=zcount)||(csize!=0xffffffffu&&csize!=zsize_cd)||(off!=0xffffffffu&&off!=zoffset))
                fail(ErrorCode::malformed,zoff,"inconsistent ZIP32/ZIP64 directory metadata");
            d={zoffset,zsize_cd,zcount};directory_end=zoff;
        }else if(saturated)fail(ErrorCode::malformed,eoff,"ZIP64 locator required");
    }else if(saturated)fail(ErrorCode::malformed,eoff,"ZIP64 locator required");
    range(directory_end,d.offset,d.size,"central directory exceeds archive");
    if(d.offset+d.size!=directory_end)fail(ErrorCode::unsupported,d.offset,"unsupported records between central directory and ZIP trailer");
    if(d.count>d.size/46u)fail(ErrorCode::malformed,d.offset,"directory count exceeds directory length");
    return d;
}
struct Entry{
    std::string raw,path;
    std::uint64_t local=0,compressed=0,uncompressed=0,data=0,end=0;
    std::uint32_t crc=0;
    std::uint16_t flags=0,method=0;
    bool dir=false,zip64_sizes=false,selected=false;
};
struct Wide{
    std::uint64_t uncompressed=0,compressed=0,local=0,disk=0;
};
Wide sizes_from_extra(std::span<const std::uint8_t> extra,Wide narrow,bool u64,bool c64,bool o64,bool d64,std::uint64_t at){
    bool seen=false;std::size_t i=0;
    while(i<extra.size()){
        if(extra.size()-i<4)fail(ErrorCode::malformed,at+i,"truncated extra field header");
        const auto tag=read_u16(extra,i),n=read_u16(extra,i+2);i+=4;
        if(n>extra.size()-i)fail(ErrorCode::malformed,at+i,"extra field extends beyond its container");
        if(tag==1){
            if(seen)fail(ErrorCode::malformed,at+i,"duplicate ZIP64 extra field");
            seen=true;auto b=extra.subspan(i,n);std::size_t p=0;
            auto wide=[&](){if(b.size()-p<8)fail(ErrorCode::malformed,at+i+p,"truncated ZIP64 size");const auto v=read_u64(b,p);p+=8;return v;};
            if(u64)narrow.uncompressed=wide();
            if(c64)narrow.compressed=wide();
            if(o64)narrow.local=wide();
            if(d64){if(b.size()-p<4)fail(ErrorCode::malformed,at+i+p,"truncated ZIP64 disk number");narrow.disk=read_u32(b,p);}
        }
        i+=n;
    }
    if((u64||c64||o64||d64)&&!seen)fail(ErrorCode::malformed,at,"missing ZIP64 extra field");
    return narrow;
}
std::string safe_path(std::string_view raw,bool dir,const Limits& limits,std::uint64_t at){
    if(raw.empty()||raw.size()>limits.max_name_bytes)fail(ErrorCode::limit,at,"empty or oversized member name");
    if(dir)raw.remove_suffix(1);
    const auto norm=data::normalize_asset_path(raw);
    std::size_t components=0,start=0;
    while(start<=norm.size()){
        auto end=norm.find('/',start);if(end==std::string::npos)end=norm.size();
        if(++components>limits.max_path_depth||end-start>255)fail(ErrorCode::limit,at,"member path depth or component length exceeds limit");
        if(end==norm.size())break;
        start=end+1;
    }
    return norm;
}
void check_flags(std::uint16_t flags,std::uint64_t at){
    if(flags&static_cast<std::uint16_t>(~0x080eu))fail(ErrorCode::unsupported,at,"encrypted or unsupported ZIP member flags");
}
std::vector<Entry> read_entries(const Reader& f,const Directory& d,const Limits& limits,const CancelCallback& cb){
    if(d.count>limits.max_entries||d.count>std::numeric_limits<std::size_t>::max()||d.size>limits.max_metadata_bytes)
        fail(ErrorCode::limit,d.offset,"directory metadata exceeds limits");
    const auto unit=sizeof(Entry)+2*sizeof(std::size_t);
    if(d.count>limits.max_metadata_bytes/unit)fail(ErrorCode::limit,d.offset,"directory index exceeds memory budget");
    std::uint64_t budget=d.count*unit;std::vector<Entry> entries;entries.reserve(static_cast<std::size_t>(d.count));
    auto cursor=d.offset;const auto end=d.offset+d.size;
    for(std::uint64_t i=0;i<d.count;++i){
        cancel(cb);range(end,cursor,46,"truncated central directory record");const auto h=f.fixed<46>(cursor);
        if(read_u32(h)!=0x02014b50u)fail(ErrorCode::malformed,cursor,"invalid central directory signature");
        Entry e;e.flags=read_u16(h,8);e.method=read_u16(h,10);e.crc=read_u32(h,16);check_flags(e.flags,cursor);
        const auto n=read_u16(h,28),x=read_u16(h,30),comment=read_u16(h,32);
        range(end,cursor+46,static_cast<std::uint64_t>(n)+x+comment,"central member metadata exceeds directory");
        if(n==0||n>limits.max_name_bytes)fail(ErrorCode::limit,cursor,"empty or oversized member name");
        const auto raw=f.bytes(cursor+46,n);e.raw.assign(raw.begin(),raw.end());
        e.dir=e.raw.back()=='/'||e.raw.back()=='\\';
        const auto attrs=read_u32(h,38),mode=(attrs>>16)&0170000u;
        if(mode==0120000u||(attrs&0x400u))fail(ErrorCode::malformed,cursor,"symbolic links and reparse points are not permitted");
        if(mode!=0&&mode!=0100000u&&mode!=0040000u)fail(ErrorCode::malformed,cursor,"special file members are not permitted");
        if((mode==0040000u||(attrs&0x10u))&&!e.dir)fail(ErrorCode::malformed,cursor,"directory name lacks trailing separator");
        if(mode==0100000u&&e.dir)fail(ErrorCode::malformed,cursor,"conflicting directory attributes");
        e.path=safe_path(e.raw,e.dir,limits,cursor);
        const auto cost=e.raw.size()+e.path.size()+2ull;
        if(cost>limits.max_metadata_bytes-budget)fail(ErrorCode::limit,cursor,"member names exceed metadata budget");
        budget+=cost;
        const auto c=read_u32(h,20),u=read_u32(h,24),o=read_u32(h,42);const auto disk=read_u16(h,34);
        e.zip64_sizes=c==0xffffffffu||u==0xffffffffu;
        const auto extra=f.bytes(cursor+46+n,x);
        const auto w=sizes_from_extra(extra,{u,c,o,disk},u==0xffffffffu,c==0xffffffffu,o==0xffffffffu,disk==0xffffu,cursor+46+n);
        if(w.disk!=0)fail(ErrorCode::unsupported,cursor,"split ZIP member is unsupported");
        e.local=w.local;e.compressed=w.compressed;e.uncompressed=w.uncompressed;
        if(e.dir&&(e.uncompressed!=0||e.crc!=0))fail(ErrorCode::malformed,cursor,"directory member has file contents");
        entries.push_back(std::move(e));cursor+=46ull+n+x+comment;
    }
    if(cursor!=end)fail(ErrorCode::unsupported,cursor,"unsupported trailing central-directory records");
    // Reject duplicate normalized paths and file-as-parent collisions globally.
    std::sort(entries.begin(),entries.end(),[](const auto& a,const auto& b){return a.path<b.path;});
    for(std::size_t i=1;i<entries.size();++i)if(entries[i-1].path==entries[i].path)
        fail(ErrorCode::malformed,entries[i].local,"duplicate normalized member path");
    for(const auto& e:entries)if(!e.dir){
        const auto prefix=e.path+"/";
        auto it=std::lower_bound(entries.begin(),entries.end(),prefix,[](const Entry& a,const std::string& p){return a.path<p;});
        if(it!=entries.end()&&it->path.starts_with(prefix))fail(ErrorCode::malformed,e.local,"file member is also a parent directory");
    }
    return entries;
}
std::uint64_t descriptor_end(const Reader& f,const Entry& e,std::uint64_t pos,std::uint64_t boundary,bool wide){
    const auto desc_size=wide?20u:12u;
    for(const auto signature:{true,false}){
        const auto n=desc_size+(signature?4u:0u);
        if(pos>boundary||n>boundary-pos)continue;
        const auto b=f.bytes(pos,n);const auto p=signature?4u:0u;
        if(signature&&read_u32(b)!=0x08074b50u)continue;
        if(read_u32(b,p)!=e.crc)continue;
        const auto c=wide?read_u64(b,p+4):read_u32(b,p+4);
        const auto u=wide?read_u64(b,p+12):read_u32(b,p+8);
        if(c==e.compressed&&u==e.uncompressed)return pos+n;
    }
    fail(ErrorCode::malformed,pos,"invalid or missing data descriptor");
}
void local_headers(const Reader& f,const Directory& d,std::vector<Entry>& entries,const CancelCallback& cb){
    std::vector<std::size_t> order;order.reserve(entries.size());for(std::size_t i=0;i<entries.size();++i)order.push_back(i);
    std::sort(order.begin(),order.end(),[&](auto a,auto b){return entries[a].local<entries[b].local;});
    for(std::size_t i=0;i<order.size();++i){
        cancel(cb);auto& e=entries[order[i]];
        const auto boundary=i+1<order.size()?entries[order[i+1]].local:d.offset;
        if(boundary>d.offset)fail(ErrorCode::malformed,e.local,"member header exceeds central directory boundary");
        range(boundary,e.local,30,"overlapping or truncated local header");const auto h=f.fixed<30>(e.local);
        if(read_u32(h)!=0x04034b50u||read_u16(h,6)!=e.flags||read_u16(h,8)!=e.method)
            fail(ErrorCode::malformed,e.local,"local and central member headers disagree");
        const auto n=read_u16(h,26),x=read_u16(h,28);
        range(boundary,e.local+30,static_cast<std::uint64_t>(n)+x,"local member metadata exceeds its range");
        if(n!=e.raw.size())fail(ErrorCode::malformed,e.local,"local and central member names disagree");
        const auto raw=f.bytes(e.local+30,n);
        if(!std::equal(raw.begin(),raw.end(),e.raw.begin(),[](std::uint8_t a,char b){return a==static_cast<std::uint8_t>(b);}))
            fail(ErrorCode::malformed,e.local,"local and central member names disagree");
        const auto c=read_u32(h,18),u=read_u32(h,22),crc=read_u32(h,14);
        const bool local_wide=c==0xffffffffu||u==0xffffffffu;
        const auto extra=f.bytes(e.local+30+n,x);
        const auto w=sizes_from_extra(extra,{u,c,0,0},u==0xffffffffu,c==0xffffffffu,false,false,e.local+30+n);
        const bool streamed=(e.flags&8u)!=0;
        if((!streamed&&(crc!=e.crc||w.compressed!=e.compressed||w.uncompressed!=e.uncompressed))||
           (streamed&&((crc!=0&&crc!=e.crc)||(w.compressed!=0&&w.compressed!=e.compressed)||(w.uncompressed!=0&&w.uncompressed!=e.uncompressed))))
            fail(ErrorCode::malformed,e.local,"local and central CRC/length declarations disagree");
        e.data=e.local+30ull+n+x;range(boundary,e.data,e.compressed,"overlapping or truncated member payload");e.end=e.data+e.compressed;
        if(streamed)e.end=descriptor_end(f,e,e.end,boundary,e.zip64_sizes||local_wide);
    }
}
std::string_view basename(std::string_view s){const auto i=s.find_last_of('/');return i==std::string_view::npos?s:s.substr(i+1);}
std::string_view extension(std::string_view s){const auto b=basename(s);const auto i=b.find_last_of('.');return i==std::string_view::npos?std::string_view{}:b.substr(i);}
bool allowed(std::string_view relative){
    const auto s=relative.find('/');const auto ext=extension(relative);
    if(s==std::string_view::npos)return ext==".esm"||ext==".esp"||ext==".esl"||ext==".bsa";
    const auto folder=relative.substr(0,s);
    if(folder=="meshes")return ext==".nif"||ext==".hkx"||ext==".kf"||ext==".egm"||ext==".tri";
    if(folder=="textures")return ext==".dds";
    if(folder=="scripts")return ext==".pex";
    if(folder=="strings")return ext==".strings"||ext==".dlstrings"||ext==".ilstrings";
    if(folder=="sound")return ext==".wav"||ext==".xwm"||ext==".fuz"||ext==".lip"||ext==".mp3"||ext==".ogg";
    if(folder=="music")return ext==".wav"||ext==".xwm"||ext==".mp3"||ext==".ogg";
    if(folder=="seq")return ext==".seq";
    if(folder=="interface")return ext==".swf"||ext==".gfx"||ext==".txt";
    if(folder=="menus")return ext==".xml";
    return false;
}
struct Selection{std::string root,prefix,master;std::size_t count=0,skipped=0;std::uint64_t bytes=0;Game game=Game::skyrim;};
Selection select(std::vector<Entry>& entries,const Limits& limits){
    Selection selected;std::size_t candidates=0;
    for(const auto& e:entries)if(!e.dir){
        const auto name=basename(e.path);
        if(name=="skyrim.esm"||name=="oblivion.esm"){
            if(++candidates!=1)fail(ErrorCode::malformed,e.local,"multiple supported masters (Skyrim.esm/Oblivion.esm) make the Data root/game ambiguous");
            const auto slash=e.path.find_last_of('/');selected.root=slash==std::string::npos?std::string{}:e.path.substr(0,slash);
            selected.master=name;selected.game=name=="oblivion.esm"?Game::oblivion:Game::skyrim;
        }
    }
    if(candidates!=1){
        fail(ErrorCode::missing,0,"Skyrim.esm or Oblivion.esm not found in selected ZIP; select a complete legally owned Data or game installation archive");
    }
    selected.prefix=selected.root.empty()?std::string{}:selected.root+"/";
    for(auto& e:entries){
        if(e.dir)continue;
        const bool within=e.path.starts_with(selected.prefix);
        const auto relative=within?std::string_view(e.path).substr(selected.prefix.size()):std::string_view{};
        if(!within||!allowed(relative)){++selected.skipped;continue;}
        if(e.method!=0&&e.method!=8)fail(ErrorCode::unsupported,e.local,"selected Data member uses unsupported compression (only stored/deflate)");
        if(e.method==0&&e.compressed!=e.uncompressed)fail(ErrorCode::malformed,e.local,"stored member has inconsistent sizes");
        if(e.uncompressed>limits.max_entry_bytes||e.uncompressed>limits.max_total_output_bytes-selected.bytes)
            fail(ErrorCode::limit,e.local,"selected data exceeds extraction size limits");
        selected.bytes+=e.uncompressed;++selected.count;e.selected=true;
    }
    return selected;
}
struct TemporaryDirectory{
    fs::path path;bool keep=false;
    TemporaryDirectory(const fs::path& root,const char* prefix){
        auto pattern=(root/(std::string(prefix)+"XXXXXX")).string();std::vector<char> chars(pattern.begin(),pattern.end());chars.push_back('\0');
        if(!::mkdtemp(chars.data()))fail(ErrorCode::io,0,"cannot create private import staging directory");
        try{path=fs::path(chars.data());}catch(...){(void)::rmdir(chars.data());throw;}
    }
    ~TemporaryDirectory(){if(!keep){std::error_code ec;fs::remove_all(path,ec);}}
};
void write_all(int fd,std::span<const std::uint8_t> b){
    std::size_t done=0;while(done<b.size()){
        ssize_t n;do{n=::write(fd,b.data()+done,b.size()-done);}while(n<0&&errno==EINTR);
        if(n<=0)fail(ErrorCode::io,0,"cannot write staged file (check free storage)");
        done+=static_cast<std::size_t>(n);
    }
}
class Reporter{
    ProgressCallback callback_;CancelCallback cancel_;std::chrono::steady_clock::time_point last_{};
public:
    Progress p;
    Reporter(ProgressCallback cb,CancelCallback c,Selection s):callback_(std::move(cb)),cancel_(std::move(c)){p.bytes_total=s.bytes;p.files_total=s.count;}
    void tick(bool force=false){
        cancel(cancel_);const auto now=std::chrono::steady_clock::now();
        if(callback_&&(force||now-last_>=std::chrono::milliseconds(200))){callback_(p);last_=now;cancel(cancel_);}
    }
};
void extract(const Reader& f,const Entry& e,const fs::path& path,Reporter& report){
    fs::create_directories(path.parent_path());
    Fd out(::open(path.c_str(),O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0600));
    if(out.n<0)fail(ErrorCode::io,e.local,"cannot create staged data member");
    constexpr std::size_t chunk=256*1024;
    // Heap buffers keep the Android JNI worker stack small.
    Bytes input(chunk),output(chunk);
    std::uint64_t produced=0,loaded=0;uLong crc=crc32(0L,Z_NULL,0);
    auto emit=[&](std::span<const std::uint8_t> b){
        if(b.size()>e.uncompressed-produced)fail(ErrorCode::malformed,e.data,"decompressed data exceeds declared length");
        write_all(out.n,b);crc=crc32(crc,b.data(),static_cast<uInt>(b.size()));
        produced+=b.size();report.p.bytes_done+=b.size();report.tick();
    };
    if(e.method==0){
        while(loaded<e.compressed){report.tick();const auto n=static_cast<std::size_t>(std::min<std::uint64_t>(chunk,e.compressed-loaded));
            auto b=std::span<std::uint8_t>(input).first(n);f.read(e.data+loaded,b);loaded+=n;emit(b);}
    }else{
        z_stream z{};if(inflateInit2(&z,-MAX_WBITS)!=Z_OK)fail(ErrorCode::io,e.data,"cannot initialize deflate reader");
        struct End{z_stream* z;~End(){inflateEnd(z);}} guard{&z};
        for(;;){
            report.tick();
            if(z.avail_in==0&&loaded<e.compressed){
                const auto n=static_cast<std::size_t>(std::min<std::uint64_t>(chunk,e.compressed-loaded));
                f.read(e.data+loaded,std::span<std::uint8_t>(input).first(n));loaded+=n;z.next_in=input.data();z.avail_in=static_cast<uInt>(n);
            }
            const auto before=z.avail_in;z.next_out=output.data();z.avail_out=static_cast<uInt>(output.size());
            const auto status=inflate(&z,Z_NO_FLUSH);const auto n=output.size()-z.avail_out;
            if(n)emit(std::span<const std::uint8_t>(output).first(n));
            if(status==Z_STREAM_END){if(loaded!=e.compressed||z.avail_in!=0)fail(ErrorCode::malformed,e.data,"trailing compressed bytes");break;}
            if(status!=Z_OK||(n==0&&before==z.avail_in))fail(ErrorCode::malformed,e.data,"invalid or incomplete deflate stream");
        }
    }
    if(produced!=e.uncompressed||static_cast<std::uint32_t>(crc)!=e.crc)fail(ErrorCode::malformed,e.data,"uncompressed size or CRC32 mismatch");
    int sync;do{sync=::fsync(out.n);}while(sync<0&&errno==EINTR);
    if(sync!=0)fail(ErrorCode::io,e.data,"cannot flush staged data member");
    out.finish();++report.p.files_done;report.tick();
}
#endif
} // namespace
Result import_fd(int borrowed_fd,const fs::path& private_imports_root,const Limits& limits,
                 ProgressCallback progress,CancelCallback cancelled){
#if SKY_ZIP_POSIX
    cancel(cancelled);Reader f(borrowed_fd,limits);const auto directory=directory_for(f);
    auto entries=read_entries(f,directory,limits,cancelled);local_headers(f,directory,entries,cancelled);
    const auto selected=select(entries,limits);cancel(cancelled);
    fs::create_directories(private_imports_root);
    if(!fs::is_directory(fs::symlink_status(private_imports_root)))fail(ErrorCode::io,0,"imports root must be a private directory, not symlink");
    const auto root=fs::canonical(private_imports_root);
    if(fs::space(root).available<selected.bytes)fail(ErrorCode::limit,0,"insufficient private storage for selected Data files");
    TemporaryDirectory staging(root,".staging-");const auto data_path=staging.path/"Data";fs::create_directory(data_path);
    Reporter reporter(std::move(progress),std::move(cancelled),selected);reporter.tick(true);
    for(const auto& e:entries)if(e.selected){
        const auto relative=e.path.substr(selected.prefix.size());reporter.p.current_path=relative;reporter.tick();
        extract(f,e,data_path/fs::path(relative),reporter);
    }
    // Filename selection is not proof of authenticity. Require the bounded
    // TES4 structural parser to index this master and identify matching framing
    // before committing the new Data tree. No game code is executed.
    reporter.p.current_path="Verifying "+selected.master;reporter.tick(true);
    {
        Fd master(::open((data_path/selected.master).c_str(),O_RDONLY|O_NOFOLLOW|O_CLOEXEC));
        if(master.n<0)fail(ErrorCode::io,0,"selected master is missing after extraction");
        data::Limits master_limits;master_limits.max_file_size=std::min(master_limits.max_file_size,limits.max_entry_bytes);
        const auto plugin=data::Plugin::open_fd(master.n,selected.master,master_limits);
        const auto expected=selected.game==Game::oblivion?data::PluginFormat::Oblivion:data::PluginFormat::SkyrimFamily;
        if(plugin.header().format!=expected||!plugin.header().has_hedr)
            fail(ErrorCode::malformed,0,"master filename and TES4 record framing disagree; select the correct game archive");
    }
    reporter.p.current_path.clear();reporter.tick(true);f.check_unchanged();
    TemporaryDirectory final(root,"import-");Result result{final.path/"Data",selected.bytes,selected.count,selected.skipped,selected.root,selected.game,selected.master};
    fs::rename(data_path,result.data_directory);final.keep=true;
    return result;
#else
    (void)borrowed_fd;(void)private_imports_root;(void)limits;(void)progress;(void)cancelled;
    fail(ErrorCode::unsupported,0,"ZIP descriptor import requires POSIX pread");
#endif
}
} // namespace sky::zipimport
