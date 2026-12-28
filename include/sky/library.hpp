#pragma once
#include "sky/data.hpp"
#include <filesystem>
#include <optional>
#include <string>
#include <string_view>
#include <vector>
namespace sky::library {
struct Issue { std::string filename; std::string detail; };
struct Limits {
 sky::data::Limits per_file{};
 std::size_t max_files=512, max_directory_entries=8192, max_plugins=256, max_archives=128;
 std::uint64_t max_asset_bytes=128ull*1024*1024;
};
struct AssetOrigin { enum class Kind{Loose,Bsa}; Kind kind; std::filesystem::path file; std::size_t archive_index=0, entry_index=0; };
class DataLibrary {
public:
 static DataLibrary open(const std::filesystem::path& data_directory, const Limits& limits={});
 const std::filesystem::path& root() const noexcept {return root_;}
 const std::vector<sky::data::Plugin>& plugins() const noexcept{return plugins_;}
 const std::vector<sky::data::BsaArchive>& archives() const noexcept{return archives_;}
 const std::vector<Issue>& issues() const noexcept{return issues_;}
 // Loose files are preferred. Multiple matching BSAs require explicit selector;
 // no fabricated Skyrim load-order precedence. Paths restricted to the selected root.
 std::optional<AssetOrigin> resolve(std::string_view relative, std::optional<std::size_t> preferred_archive={}) const;
 sky::data::Bytes read(std::string_view relative, std::optional<std::size_t> preferred_archive={}) const;
private:
 std::filesystem::path root_;
 Limits limits_{};
 std::vector<sky::data::Plugin> plugins_;
 std::vector<sky::data::BsaArchive> archives_;
 std::vector<Issue> issues_;
};
}
