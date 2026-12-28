#pragma once
#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <functional>
#include <string>

namespace sky::zipimport {
enum class Game { skyrim, oblivion }; // identifies framed master family, not authenticity/version
// Conservative limits for a whole-game ZIP; extraction streams in bounded chunks.
struct Limits {
    std::uint64_t max_zip_bytes = 128ull << 30;
    std::uint64_t max_total_output_bytes = 96ull << 30;
    std::uint64_t max_entry_bytes = 16ull << 30;
    std::uint64_t max_metadata_bytes = 128ull << 20;
    std::size_t max_entries = 250000;
    std::size_t max_name_bytes = 1024;
    std::size_t max_path_depth = 64;
};
struct Progress {
    std::uint64_t bytes_done=0,bytes_total=0;
    std::size_t files_done=0,files_total=0;
    std::string current_path;
};
struct Result {
    std::filesystem::path data_directory;
    std::uint64_t extracted_bytes=0;
    std::size_t extracted_files=0,skipped_files=0;
    std::string archive_data_root;
    Game game=Game::skyrim;
    std::string master_filename;
};
using ProgressCallback=std::function<void(const Progress&)>;
using CancelCallback=std::function<bool()>;
// POSIX/Android, explicitly authorized seekable regular-file descriptor. The
// original fd is borrowed, retained duplicate is closed on return, and pread
// does not modify caller cursor. No executable files are extracted/executed.
// Output is a new committed private_imports_root/import-XXXXXX/Data; existing
// imports are never overwritten. Exceptions remove this attempt's staging.
// The caller must pass an app-private, trusted destination (not shared storage).
Result import_fd(int borrowed_fd,const std::filesystem::path& private_imports_root,
                 const Limits& limits={},ProgressCallback progress={},CancelCallback cancelled={});
} // namespace sky::zipimport
