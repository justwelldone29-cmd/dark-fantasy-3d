#pragma once

#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <limits>
#include <memory>
#include <optional>
#include <span>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

namespace sky::data {

namespace detail { struct FileDescriptor; struct PluginIndex; }

// Byte utilities interpret on-disk little-endian data independently of host alignment.
using Bytes = std::vector<std::uint8_t>;
inline constexpr std::uint32_t no_group = std::numeric_limits<std::uint32_t>::max();
inline constexpr std::uint32_t compressed_record = 0x00040000u;
constexpr std::uint32_t fourcc(const char (&t)[5]) noexcept {
    return static_cast<std::uint32_t>(static_cast<std::uint8_t>(t[0])) |
           (static_cast<std::uint32_t>(static_cast<std::uint8_t>(t[1])) << 8u) |
           (static_cast<std::uint32_t>(static_cast<std::uint8_t>(t[2])) << 16u) |
           (static_cast<std::uint32_t>(static_cast<std::uint8_t>(t[3])) << 24u);
}
std::string tag_string(std::uint32_t tag);
std::uint16_t read_u16(std::span<const std::uint8_t>, std::size_t offset = 0);
std::uint32_t read_u32(std::span<const std::uint8_t>, std::size_t offset = 0);
std::uint64_t read_u64(std::span<const std::uint8_t>, std::size_t offset = 0);
std::int32_t read_i32(std::span<const std::uint8_t>, std::size_t offset = 0);
float read_f32(std::span<const std::uint8_t>, std::size_t offset = 0);

enum class ErrorCode { io, truncated, malformed, unsupported, limit, missing, changed };
class DataError : public std::runtime_error {
public:
    DataError(ErrorCode code, std::uint64_t offset, std::string message);
    [[nodiscard]] ErrorCode code() const noexcept { return code_; }
    [[nodiscard]] std::uint64_t offset() const noexcept { return offset_; }
private:
    ErrorCode code_;
    std::uint64_t offset_;
};

// Explicit memory/metadata caps; callers can impose tighter budgets on Android.
// Files are indexed by offset, not read into RAM wholesale. Byte caps apply per read.
struct Limits {
    std::uint64_t max_file_size = 8ull * 1024 * 1024 * 1024;
    std::uint32_t max_records = 2'000'000;
    std::uint32_t max_groups = 1'000'000;
    std::uint32_t max_depth = 48;
    std::uint32_t max_subrecords = 262'144;
    std::uint32_t max_record_bytes = 64u * 1024 * 1024;
    std::uint32_t max_archive_entries = 1'000'000;
    std::uint32_t max_archive_folders = 250'000;
    std::uint32_t max_entry_bytes = 128u * 1024 * 1024;
    std::uint32_t max_name_bytes = 1024;
    std::uint64_t max_metadata_bytes = 192ull * 1024 * 1024;
};

struct Record {
    std::uint32_t type = 0, flags = 0, form_id = 0, data_size = 0;
    std::uint32_t version_control = 0;
    std::uint16_t form_version = 0, unknown = 0;
    std::uint64_t offset = 0, payload_offset = 0;
    std::uint32_t parent_group = no_group;
    [[nodiscard]] bool compressed() const noexcept { return (flags & compressed_record) != 0; }
    [[nodiscard]] bool deleted() const noexcept { return (flags & 0x20u) != 0; }
    [[nodiscard]] std::uint8_t raw_plugin_index() const noexcept { return static_cast<std::uint8_t>(form_id >> 24u); }
    [[nodiscard]] std::uint32_t raw_object_id() const noexcept { return form_id & 0x00ffffffu; }
};

struct Group {
    std::uint32_t label = 0, size = 0, parent_group = no_group;
    std::int32_t type = 0;
    std::uint32_t version_control = 0, unknown = 0;
    std::uint64_t offset = 0;
};

struct Subrecord {
    std::uint32_t type = 0;
    std::uint32_t offset = 0; // offset into uncompressed RecordPayload::bytes, excluding its own header
    std::uint32_t size = 0;
};

struct RecordPayload {
    Bytes bytes;
    std::vector<Subrecord> fields;
    [[nodiscard]] std::span<const std::uint8_t> view(const Subrecord&) const;
    [[nodiscard]] const Subrecord* find(std::uint32_t type) const noexcept;
};

// Classification is record/GRUP framing, not proof of game/version compatibility.
enum class PluginFormat { Oblivion, SkyrimFamily };

struct PluginHeader {
    PluginFormat format = PluginFormat::SkyrimFamily;
    float version = 0;
    std::uint32_t declared_record_count = 0, next_object_id = 0, flags = 0;
    bool has_hedr = false;
    std::vector<std::string> masters; // raw ordered names, never resolved as filesystem paths
    [[nodiscard]] std::uint32_t header_size() const noexcept { return format==PluginFormat::Oblivion?20u:24u; }
    [[nodiscard]] bool localized() const noexcept { return format==PluginFormat::SkyrimFamily && (flags & 0x80u) != 0; }
    [[nodiscard]] bool light() const noexcept { return format==PluginFormat::SkyrimFamily && (flags & 0x200u) != 0; }
    [[nodiscard]] bool master() const noexcept { return (flags & 1u) != 0; }
};

// Oblivion 20-byte or Skyrim-family 24-byte record/GRUP framing, auto-detected
// from the first TES4 HEDR subrecord. Lazy subrecords, raw FormIDs.
// No implicit load-order or ESL FormID resolution is performed here.
class Plugin {
public:
    static Plugin open(const std::filesystem::path&, const Limits& = {});
    // POSIX/Android: duplicate a borrowed readable regular-file descriptor.
    // The caller owns its original fd; parser copies retain their own shared
    // CLOEXEC duplicate. Uses pread (no change to caller offset), never writes.
    // display_name is a basename for metadata, never reopened as a path.
    static Plugin open_fd(int borrowed_fd, const std::filesystem::path& display_name,
                          const Limits& = {});
    [[nodiscard]] const std::filesystem::path& path() const noexcept { return path_; }
    // Copies share immutable index storage, not a second potentially enormous
    // record/group array. Lazy payload reads remain individually bounded.
    [[nodiscard]] const std::vector<Record>& records() const noexcept;
    [[nodiscard]] const std::vector<Group>& groups() const noexcept;
    [[nodiscard]] const PluginHeader& header() const noexcept;
    [[nodiscard]] std::uint64_t metadata_bytes() const noexcept; // retained capacity estimate; shared by copies
    [[nodiscard]] RecordPayload read_record(std::size_t index) const;
private:
    Plugin() = default;
    static Plugin open_source(const std::filesystem::path&, const Limits&,
                              std::shared_ptr<const detail::FileDescriptor>);
    std::filesystem::path path_;
    std::shared_ptr<const detail::FileDescriptor> descriptor_;
    Limits limits_;
    std::uint64_t file_size_ = 0;
    std::shared_ptr<const detail::PluginIndex> index_;
};

struct BsaHeader {
    std::uint32_t version = 0, flags = 0, content_flags = 0;
    std::uint32_t folder_count = 0, file_count = 0;
    std::uint32_t folder_names_length = 0, file_names_length = 0;
    bool noncanonical_folder_offsets = false; // indexed sequentially, not by these advisory offsets
    [[nodiscard]] bool compressed_by_default() const noexcept { return (flags & 4u) != 0; }
    // Per-file embedded names were introduced after Oblivion (v103). Some
    // third-party v103 packers set this flag despite not writing prefixes.
    [[nodiscard]] bool embedded_names() const noexcept { return version >= 104 && (flags & 0x100u) != 0; }
};

struct ArchiveEntry {
    std::string path; // normalized slash-separated lowercase ASCII when full names exist; empty otherwise
    std::uint64_t folder_hash = 0, file_hash = 0;
    std::uint32_t stored_size = 0; // includes any embedded-name and uncompressed-size prefix
    std::uint32_t data_offset = 0;
    bool compressed = false;
};

// Validate and normalize a relative asset path without touching the filesystem.
// Absolute, traversal, control, empty, drive and ambiguous path components are refused.
std::string normalize_asset_path(std::string_view);

// PC BSA v103/104/105. Metadata is indexed once; reads reopen and bound each entry.
// No file extraction/write API and no hidden download or game-data bundling.
class BsaArchive {
public:
    static BsaArchive open(const std::filesystem::path&, const Limits& = {});
    // Same borrowed-fd, read-only and basename contract as Plugin::open_fd.
    static BsaArchive open_fd(int borrowed_fd, const std::filesystem::path& display_name,
                              const Limits& = {});
    [[nodiscard]] const std::filesystem::path& path() const noexcept { return path_; }
    [[nodiscard]] const BsaHeader& header() const noexcept { return header_; }
    [[nodiscard]] const std::vector<ArchiveEntry>& entries() const noexcept { return entries_; }
    [[nodiscard]] std::uint64_t metadata_bytes() const noexcept; // retained capacity estimate
    [[nodiscard]] std::optional<std::size_t> find(std::string_view relative_path) const;
    [[nodiscard]] Bytes read(std::size_t index) const;
    [[nodiscard]] Bytes read(std::string_view relative_path) const;
private:
    BsaArchive() = default;
    static BsaArchive open_source(const std::filesystem::path&, const Limits&,
                                  std::shared_ptr<const detail::FileDescriptor>);
    std::filesystem::path path_;
    std::shared_ptr<const detail::FileDescriptor> descriptor_;
    Limits limits_;
    std::uint64_t file_size_ = 0;
    BsaHeader header_;
    std::vector<ArchiveEntry> entries_;
    std::vector<std::size_t> named_; // sorted by normalized path; no attacker-controlled hash table
    std::vector<std::size_t> hashed_; // unnamed entries sorted by ordered (folder hash, file hash)
};

} // namespace sky::data
