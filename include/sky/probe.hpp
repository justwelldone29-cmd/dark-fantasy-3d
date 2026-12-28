#pragma once
#include "sky/types.hpp"
#include <filesystem>
#include <functional>
#include <optional>
#include <string>
#include <string_view>
#include <vector>
namespace sky::probe {
struct Check { std::string name; bool ok=false; std::string detail; };
struct Report {
 std::vector<Check> checks;
 SceneFrame frame;
 std::function<std::optional<float>(Vec3)> terrain_height; // Optional local technical terrain sample, no game simulation. // Imported technical primitive only; no fabricated RPG content.
 std::optional<Vec3> spawn_feet;
 float spawn_yaw=0.f;
 std::string summary() const;
 bool ok() const noexcept;
};
// Creates only original binary-format fixtures in writable_directory; never reads/offers game assets.
Report run_technical_probe(const std::filesystem::path& writable_directory);
Report run_terrain_probe(const std::filesystem::path& writable_directory);
Report run_location_probe(const std::filesystem::path& writable_directory);
Report run_oblivion_location_probe(const std::filesystem::path& writable_directory);
Report run_imported_cell_probe(const std::filesystem::path& data_directory, const std::function<void(std::string_view)>& progress={});
// Inspects user-provided local directory, reads only permitted data files; does not launch a game.
Report probe_directory(const std::filesystem::path& data_directory);
}
