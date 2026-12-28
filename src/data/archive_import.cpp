#include "sky/archive_import.hpp"
#include "sky/data.hpp"
#include "rar_headers.hpp"
#include <archive.h>
#include <archive_entry.h>
#include <algorithm>
#include <array>
#include <cerrno>
#include <chrono>
#include <cstring>
#include <limits>
#include <memory>
#include <span>
#include <string_view>
#include <vector>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

namespace sky::archiveimport {
namespace fs=std::filesystem;
using namespace zipimport;
using data::ErrorCode;
namespace {
[[noreturn]] void fail(ErrorCode code,std::uint64_t offset,const std::string& msg) {
    throw data::DataError(code,offset,"RAR import: "+msg);
}
void check_cancel(const CancelCallback& cancelled) {
    if(cancelled && cancelled()) fail(ErrorCode::io,0,"cancelled");
}
struct Fd {
    int n=-1;
    explicit Fd(int value=-1):n(value){}
    Fd(const Fd&)=delete; Fd& operator=(const Fd&)=delete;
    ~Fd(){if(n>=0)(void)::close(n);}
    void finish(){const int f=n;n=-1;if(::close(f)!=0)fail(ErrorCode::io,0,"file close failed");}
};
class Reader {
    struct stat start_{};
    Fd fd_;
public:
    std::uint64_t size=0;
    Reader(int borrowed,const Limits& limits) {
        do {fd_.n=::fcntl(borrowed,F_DUPFD_CLOEXEC,0);} while(fd_.n<0&&errno==EINTR);
        if(fd_.n<0) fail(ErrorCode::io,0,"cannot retain selected descriptor");
        const auto flags=::fcntl(fd_.n,F_GETFL);
        if(flags<0||(flags&O_ACCMODE)==O_WRONLY) fail(ErrorCode::io,0,"selected descriptor is not readable");
#ifdef O_PATH
        if(flags&O_PATH)fail(ErrorCode::io,0,"selected descriptor is not readable");
#endif
        if(::fstat(fd_.n,&start_)!=0 || !S_ISREG(start_.st_mode) || start_.st_size<0)
            fail(ErrorCode::unsupported,0,"archive must be one seekable regular file with known length");
        size=static_cast<std::uint64_t>(start_.st_size);
        if(size>limits.max_zip_bytes || size>static_cast<std::uint64_t>(std::numeric_limits<off_t>::max()))
            fail(ErrorCode::limit,0,"archive exceeds maximum size");
    }
    void read(std::uint64_t off,std::span<std::uint8_t> bytes)const {
        if(off>size||bytes.size()>size-off)fail(ErrorCode::truncated,off,"read outside selected archive");
        std::size_t done=0;
        while(done<bytes.size()) {
            ssize_t n;do{n=::pread(fd_.n,bytes.data()+done,bytes.size()-done,static_cast<off_t>(off+done));}while(n<0&&errno==EINTR);
            if(n<0)fail(ErrorCode::io,off+done,"selected descriptor read failed");
            if(n==0)fail(ErrorCode::truncated,off+done,"archive ended during read");
            done+=static_cast<std::size_t>(n);
        }
    }
    [[nodiscard]] std::uint64_t max_read(std::uint64_t position,std::uint64_t bytes)const noexcept {
        return position>size?0:std::min(bytes,size-position);
    }
    void check_unchanged()const {
        struct stat now{};
        if(::fstat(fd_.n,&now)!=0||now.st_size!=start_.st_size||now.st_ino!=start_.st_ino||now.st_dev!=start_.st_dev||
           now.st_mtime!=start_.st_mtime||now.st_ctime!=start_.st_ctime
#if defined(__linux__) || defined(__ANDROID__)
           ||now.st_mtim.tv_nsec!=start_.st_mtim.tv_nsec||now.st_ctim.tv_nsec!=start_.st_ctim.tv_nsec
#endif
        )fail(ErrorCode::changed,0,"selected archive changed during import");
    }
};
constexpr std::array<std::uint8_t,7> rar4{0x52,0x61,0x72,0x21,0x1a,0x07,0x00};
constexpr std::array<std::uint8_t,8> rar5{0x52,0x61,0x72,0x21,0x1a,0x07,0x01,0x00};
template<std::size_t N> bool starts(std::span<const std::uint8_t> prefix,const std::array<std::uint8_t,N>& magic) {
    return prefix.size()>=N&&std::equal(magic.begin(),magic.end(),prefix.begin());
}
// Libarchive input callbacks use pread, never dup+seek (which shares the
// original open-file-description cursor). Reads/skips are bounded; do not
// throw C++ exceptions through C callbacks and do not open other volumes.
struct Cursor {
    const Reader& f;
    const CancelCallback& cancel;
    std::uint64_t pos=0;
    std::vector<std::uint8_t> buffer=std::vector<std::uint8_t>(256*1024);
};
la_ssize_t read_callback(struct archive* a,void* context,const void** out) noexcept {
    auto& c=*static_cast<Cursor*>(context);
    try {
        check_cancel(c.cancel);
        const auto n=static_cast<std::size_t>(c.f.max_read(c.pos,c.buffer.size()));
        *out=c.buffer.data();
        if(n){c.f.read(c.pos,std::span(c.buffer).first(n));c.pos+=n;}
        return static_cast<la_ssize_t>(n);
    }catch(const std::exception& e){archive_set_error(a,EIO,"%s",e.what());return -1;}
    catch(...){archive_set_error(a,EIO,"archive callback failed");return -1;}
}
la_int64_t skip_callback(struct archive* a,void* context,la_int64_t count) noexcept {
    auto& c=*static_cast<Cursor*>(context);
    try {
        check_cancel(c.cancel);
        if(count<0)fail(ErrorCode::malformed,c.pos,"negative skip");
        const auto n=c.f.max_read(c.pos,static_cast<std::uint64_t>(count));c.pos+=n;
        return static_cast<la_int64_t>(n);
    }catch(const std::exception& e){archive_set_error(a,EIO,"%s",e.what());return -1;}
    catch(...){archive_set_error(a,EIO,"archive callback failed");return -1;}
}
class ArchiveReader {
    Cursor cursor_;
    struct Free{void operator()(struct archive* a)const noexcept{if(a)archive_read_free(a);}};
    std::unique_ptr<struct archive,Free> a_;
    bool v5_;
public:
    ArchiveReader(const Reader& f,const CancelCallback& cb,bool v5):cursor_{f,cb},a_(archive_read_new()),v5_(v5) {
        if(!a_)fail(ErrorCode::io,0,"cannot allocate archive reader");
        require(archive_read_support_filter_none(a_.get()),"initialize unfiltered input");
        require(v5_?archive_read_support_format_rar5(a_.get()):archive_read_support_format_rar(a_.get()),"initialize RAR decoder");
        require(archive_read_open2(a_.get(),&cursor_,nullptr,read_callback,skip_callback,nullptr),"open archive");
    }
    [[nodiscard]] std::uint64_t pos()const noexcept{return cursor_.pos;}
    void require(int status,const char* operation)const {
        if(status!=ARCHIVE_OK) {
            check_cancel(cursor_.cancel);
            const char* error=archive_error_string(a_.get());
            fail(ErrorCode::malformed,pos(),std::string(operation)+": "+(error?error:"invalid or unsupported RAR data"));
        }
    }
    struct archive_entry* next() {
        check_cancel(cursor_.cancel);
        struct archive_entry* e=nullptr;
        const auto r=archive_read_next_header(a_.get(),&e);
        if(r==ARCHIVE_EOF) {
            if(archive_read_has_encrypted_entries(a_.get())==1)fail(ErrorCode::unsupported,pos(),"encrypted RAR entries unsupported");
            return nullptr;
        }
        require(r,"read member header");
        if(!e||archive_format(a_.get())!=(v5_?ARCHIVE_FORMAT_RAR_V5:ARCHIVE_FORMAT_RAR))
            fail(ErrorCode::malformed,pos(),"archive format disagrees with RAR signature");
        return e;
    }
    void skip(){check_cancel(cursor_.cancel);require(archive_read_data_skip(a_.get()),"skip member");}
    template<class Emit>void extract(std::uint64_t declared,Emit emit) {
        std::uint64_t produced=0;
        unsigned empty_blocks=0;
        for(;;) {
            check_cancel(cursor_.cancel);
            const void* p=nullptr;std::size_t n=0;la_int64_t offset=0;
            const auto r=archive_read_data_block(a_.get(),&p,&n,&offset);
            if(r==ARCHIVE_EOF)break; // consume all bytes; raw header CRC checked by caller
            require(r,"decode member or verify checksum");
            // Some real compressed RAR5 streams yield an empty successful
            // block while the decoder advances internal state. Accept that
            // bounded no-output step, but never loop indefinitely.
            if(!n){if(++empty_blocks>1024)fail(ErrorCode::malformed,pos(),"too many empty decode blocks");continue;}
            empty_blocks=0;
            if(offset<0||static_cast<std::uint64_t>(offset)!=produced||n>declared-produced||!p)
                fail(ErrorCode::malformed,pos(),"member data is sparse, out of order or exceeds declared length");
            emit(std::span(static_cast<const std::uint8_t*>(p),n));produced+=n;
        }
        if(produced!=declared)fail(ErrorCode::truncated,pos(),"unpacked member size mismatch");
    }
};
struct Entry {std::string path;std::uint64_t size=0;bool directory=false,selected=false;std::optional<std::uint32_t> crc;};
Entry entry_from(struct archive_entry* raw,const Limits& limits,std::uint64_t at) {
    if(archive_entry_is_encrypted(raw)>0)fail(ErrorCode::unsupported,at,"encrypted RAR members unsupported");
    if(archive_entry_symlink(raw)||archive_entry_hardlink(raw)||archive_entry_sparse_count(raw)>0)
        fail(ErrorCode::malformed,at,"links and sparse members are not permitted");
    const auto type=archive_entry_filetype(raw);
    if(type!=AE_IFREG&&type!=AE_IFDIR)fail(ErrorCode::malformed,at,"special file members are not permitted");
    const bool dir=type==AE_IFDIR;
    const char* name=archive_entry_pathname_utf8(raw);
    if(!name)name=archive_entry_pathname(raw);
    if(!name||!name[0])fail(ErrorCode::malformed,at,"empty member path");
    std::string_view path(name);
    if(path.size()>limits.max_name_bytes)fail(ErrorCode::limit,at,"member path exceeds length limit");
    if(dir&&!path.empty()&&(path.back()=='/'||path.back()=='\\'))path.remove_suffix(1);
    auto normalized=data::normalize_asset_path(path);
    std::size_t components=0,start=0;
    for(;;) {
        auto end=normalized.find('/',start);if(end==std::string::npos)end=normalized.size();
        if(++components>limits.max_path_depth||end-start>255)fail(ErrorCode::limit,at,"member path depth or component too long");
        if(end==normalized.size())break;
        start=end+1;
    }
    if(!archive_entry_size_is_set(raw)||archive_entry_size(raw)<0)fail(ErrorCode::unsupported,at,"unknown RAR member size");
    const auto size=static_cast<std::uint64_t>(archive_entry_size(raw));
    if(dir&&size)fail(ErrorCode::malformed,at,"directory member has data");
    if(size>limits.max_entry_bytes)fail(ErrorCode::limit,at,"member exceeds unpacked size limit");
    return {std::move(normalized),size,dir,false,{}};
}
std::vector<Entry> scan(const Reader& f,bool v5,const Limits& limits,const CancelCallback& cb,
                        const std::vector<detail::RawMember>& raw_members) {
    ArchiveReader a(f,cb,v5);std::vector<Entry> entries;
    std::uint64_t budget=0,unpacked_total=0;
    while(auto raw=a.next()) {
        if(entries.size()>=limits.max_entries)fail(ErrorCode::limit,a.pos(),"too many archive members");
        auto e=entry_from(raw,limits,a.pos());
        if(entries.size()>=raw_members.size()||e.size!=raw_members[entries.size()].size)
            fail(ErrorCode::malformed,a.pos(),"decoded file inventory conflicts with raw RAR headers");
        e.crc=raw_members[entries.size()].crc;
        const auto cost=sizeof(Entry)+e.path.size()+sizeof(std::size_t)*2+1;
        if(cost>limits.max_metadata_bytes-budget)fail(ErrorCode::limit,a.pos(),"member metadata budget exceeded");
        budget+=cost;
        // Solid compression may need preceding skipped data to decode a
        // selected member. Bound declared unpacked size across ALL members.
        if(e.size>limits.max_total_output_bytes-unpacked_total)fail(ErrorCode::limit,a.pos(),"archive unpacked size budget exceeded");
        unpacked_total+=e.size;entries.push_back(std::move(e));a.skip();
    }
    if(entries.size()!=raw_members.size())fail(ErrorCode::malformed,a.pos(),"decoder skipped raw RAR file members");
    // Preserve original member sequence for the second pass. Sorted
    // indices detect duplicate normalized names/path-parent conflicts.
    std::vector<std::size_t> order(entries.size());for(std::size_t i=0;i<order.size();++i)order[i]=i;
    std::sort(order.begin(),order.end(),[&](auto x,auto y){return entries[x].path<entries[y].path;});
    for(std::size_t i=1;i<order.size();++i)if(entries[order[i-1]].path==entries[order[i]].path)
        fail(ErrorCode::malformed,0,"duplicate normalized member path");
    for(const auto& e:entries)if(!e.directory){
        const auto prefix=e.path+"/";
        const auto it=std::lower_bound(order.begin(),order.end(),prefix,[&](auto i,const auto& p){return entries[i].path<p;});
        if(it!=order.end()&&entries[*it].path.starts_with(prefix))fail(ErrorCode::malformed,0,"file member is also parent directory");
    }
    return entries;
}
std::string_view basename(std::string_view s){const auto i=s.find_last_of('/');return i==s.npos?s:s.substr(i+1);}
std::string_view extension(std::string_view s){const auto b=basename(s);const auto i=b.find_last_of('.');return i==b.npos?std::string_view{}:b.substr(i);}
// Same deliberately conservative local Data policy as ZIP. No EXE/DLL,
// installer, middleware or arbitrary archive files are extracted.
bool allowed(std::string_view relative){
    const auto s=relative.find('/');const auto ext=extension(relative);
    if(s==relative.npos)return ext==".esm"||ext==".esp"||ext==".esl"||ext==".bsa";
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
Selection select(std::vector<Entry>& entries,const Limits& limits) {
    Selection selection;
    for(const auto& e:entries)if(!e.directory){
        const auto name=basename(e.path);
        if(name=="skyrim.esm"||name=="oblivion.esm") {
            if(!selection.master.empty())fail(ErrorCode::malformed,0,"multiple supported masters make Data root/game ambiguous");
            const auto slash=e.path.find_last_of('/');selection.root=slash==e.path.npos?std::string{}:e.path.substr(0,slash);
            selection.master=name;selection.game=name=="oblivion.esm"?Game::oblivion:Game::skyrim;
        }
    }
    if(selection.master.empty())fail(ErrorCode::missing,0,"Skyrim.esm or Oblivion.esm not found; supply a complete legally owned Data archive");
    selection.prefix=selection.root.empty()?std::string{}:selection.root+"/";
    for(auto& e:entries)if(!e.directory) {
        if(!e.path.starts_with(selection.prefix)||!allowed(std::string_view(e.path).substr(selection.prefix.size()))) {++selection.skipped;continue;}
        if(e.size>limits.max_total_output_bytes-selection.bytes)fail(ErrorCode::limit,0,"selected Data byte budget exceeded");
        selection.bytes+=e.size;++selection.count;e.selected=true;
    }
    return selection;
}
struct Stage {
    fs::path path;bool keep=false;
    Stage(const fs::path& root,const char* prefix) {
        auto pattern=(root/(std::string(prefix)+"XXXXXX")).string();std::vector<char> chars(pattern.begin(),pattern.end());chars.push_back('\0');
        if(!::mkdtemp(chars.data()))fail(ErrorCode::io,0,"cannot create private import directory");
        try{path=fs::path(chars.data());}catch(...){(void)::rmdir(chars.data());throw;}
    }
    ~Stage(){if(!keep){std::error_code ec;fs::remove_all(path,ec);}}
};
void write_all(int fd,std::span<const std::uint8_t> bytes) {
    std::size_t done=0;
    while(done<bytes.size()){
        ssize_t n;do{n=::write(fd,bytes.data()+done,bytes.size()-done);}while(n<0&&errno==EINTR);
        if(n<=0)fail(ErrorCode::io,0,"cannot write staged member (check storage)");
        done+=static_cast<std::size_t>(n);
    }
}
struct Reporter {
    const ProgressCallback& cb;const CancelCallback& cancel;Progress p;std::chrono::steady_clock::time_point last{};
    void tick(bool force=false) {
        check_cancel(cancel);const auto now=std::chrono::steady_clock::now();
        if(cb&&(force||now-last>=std::chrono::milliseconds(200))){cb(p);last=now;check_cancel(cancel);}
    }
};
Result import_rar(const Reader& f,bool v5,const fs::path& private_root,const Limits& limits,
                  const ProgressCallback& progress,const CancelCallback& cancelled) {
    check_cancel(cancelled);
    const auto raw_members=detail::scan_raw_rar_headers(f,v5,limits,cancelled);
    // First pass determines selected Data file names and bytes without
    // writing anything. Second pass streams ONLY those files, checking the
    // member sequence and sizes against the first pass.
    auto entries=scan(f,v5,limits,cancelled,raw_members);const auto selection=select(entries,limits);f.check_unchanged();
    fs::create_directories(private_root);
    if(!fs::is_directory(fs::symlink_status(private_root)))fail(ErrorCode::io,0,"imports root must be private directory, not symlink");
    const auto root=fs::canonical(private_root);
    if(fs::space(root).available<selection.bytes)fail(ErrorCode::limit,0,"insufficient private storage for selected Data files");
    Stage staging(root,".staging-");const auto data_path=staging.path/"Data";fs::create_directory(data_path);
    Reporter report{progress,cancelled,{0,selection.bytes,0,selection.count,{}}};report.tick(true);
    ArchiveReader a(f,cancelled,v5);
    std::size_t i=0;
    while(auto raw=a.next()){
        if(i>=entries.size())fail(ErrorCode::changed,a.pos(),"member sequence changed after scan");
        const auto current=entry_from(raw,limits,a.pos());const auto& expected=entries[i++];
        if(current.path!=expected.path||current.size!=expected.size||current.directory!=expected.directory)
            fail(ErrorCode::changed,a.pos(),"member metadata changed after scan");
        if(!expected.selected){a.skip();continue;}
        const auto relative=expected.path.substr(selection.prefix.size());
        report.p.current_path=relative;report.tick();
        const auto path=data_path/fs::path(relative);fs::create_directories(path.parent_path());
        Fd out(::open(path.c_str(),O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0600));
        if(out.n<0)fail(ErrorCode::io,a.pos(),"cannot create staged Data member");
        std::uint32_t checksum=0;
        a.extract(expected.size,[&](std::span<const std::uint8_t> b){
            checksum=detail::raw_rar::crc(b,checksum);
            write_all(out.n,b);report.p.bytes_done+=b.size();report.tick();
        });
        if(expected.crc&&checksum!=*expected.crc)fail(ErrorCode::malformed,a.pos(),"unpacked member CRC32 mismatch");
        int synced;do{synced=::fsync(out.n);}while(synced<0&&errno==EINTR);
        if(synced!=0)fail(ErrorCode::io,a.pos(),"cannot flush staged Data member");
        out.finish();++report.p.files_done;report.tick();
    }
    if(i!=entries.size()||report.p.files_done!=selection.count||report.p.bytes_done!=selection.bytes)
        fail(ErrorCode::changed,a.pos(),"unexpected archive inventory after extraction");
    // Filename is not authenticity. Validate the entire selected master
    // via the bounded native parser and verify classic/TES5 record framing.
    report.p.current_path="Verifying "+selection.master;report.tick(true);
    {
        Fd master(::open((data_path/selection.master).c_str(),O_RDONLY|O_NOFOLLOW|O_CLOEXEC));
        if(master.n<0)fail(ErrorCode::io,0,"selected master missing after extraction");
        data::Limits master_limits;master_limits.max_file_size=std::min(master_limits.max_file_size,limits.max_entry_bytes);
        const auto plugin=data::Plugin::open_fd(master.n,selection.master,master_limits);
        const auto expected=selection.game==Game::oblivion?data::PluginFormat::Oblivion:data::PluginFormat::SkyrimFamily;
        if(plugin.header().format!=expected||!plugin.header().has_hedr)
            fail(ErrorCode::malformed,0,"master filename and TES4 record framing disagree");
    }
    report.p.current_path.clear();report.tick(true);f.check_unchanged();
    Stage final(root,"import-");Result result{final.path/"Data",selection.bytes,selection.count,selection.skipped,selection.root,selection.game,selection.master};
    fs::rename(data_path,result.data_directory);final.keep=true;return result;
}
} // namespace
zipimport::Result import_game_fd(int borrowed_fd,const fs::path& private_imports_root,
                                const Limits& limits,ProgressCallback progress,CancelCallback cancelled){
    check_cancel(cancelled);Reader f(borrowed_fd,limits);
    std::array<std::uint8_t,8> prefix{};const auto bytes=std::span(prefix).first(static_cast<std::size_t>(std::min<std::uint64_t>(f.size,prefix.size())));
    f.read(0,bytes);
    if(starts(bytes,rar5))return import_rar(f,true,private_imports_root,limits,progress,cancelled);
    if(starts(bytes,rar4))return import_rar(f,false,private_imports_root,limits,progress,cancelled);
    // Preserve mature ZIP diagnostics and behavior for non-RAR signatures.
    // ZIP reader retains its own descriptor and does not change caller offset.
    return zipimport::import_fd(borrowed_fd,private_imports_root,limits,std::move(progress),std::move(cancelled));
}
} // namespace sky::archiveimport
