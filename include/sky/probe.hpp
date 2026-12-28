#pragma once
#include "sky/types.hpp"
#include <filesystem>
#include <string>
#include <vector>
namespace sky::probe {
struct Check { std::string name; bool ok=false; std::string detail; };
struct Report {
 std::vector<Check> checks;
 SceneFrame frame; // Imported technical primitive only; no fabricated RPG content.
 std::string summary() const;
 bool ok() const noexcept;
};
// Creates only original binary-format fixtures in writable_directory; never reads/offers game assets.
Report run_technical_probe(const std::filesystem::path& writable_directory);
// Inspects user-provided local directory, reads only permitted data files; does not launch a game.
Report probe_directory(const std::filesystem::path& data_directory);
}
