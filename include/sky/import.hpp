#pragma once
#include "sky/library.hpp"
#include "sky/world.hpp"
#include "sky/types.hpp"
#include <cstddef>
#include <string>
#include <string_view>
#include <functional>
#include <vector>
namespace sky::importer {
struct Request {
 std::vector<std::string> ordered_plugins; // Explicit dependencies-first filenames, not guessed.
 world::FormId normalized_cell=0;
 bool include_land=true;
 std::size_t max_refs=512, max_meshes=256, max_vertices=250000, max_indices=750000;
 std::size_t max_texture_bytes=64u*1024u*1024u;
 std::uint32_t max_texture_dimension=4096;
};
struct Result {
 SceneFrame frame;
 std::size_t refs_total=0, refs_loaded=0, refs_skipped=0, static_meshes=0, terrain_vertices=0;
 std::vector<std::string> diagnostics;
};
// Read-only original game data import for one explicit cell. Geometry currently
// colored, not full Skyrim materials or skinned animations. Unsupported data is
// reported, never replaced with invented scenery.
Result import_cell(const library::DataLibrary&, const Request&);
// Reuse an already indexed load order for multiple cells; caller owns index.
Result import_indexed_cell(const library::DataLibrary&, world::Index&, const Request&);
struct PreviewResult {Result imported; world::FormId cell=0; std::string world_name; std::string master_name;};
// One bounded exterior cell from the unique Skyrim.esm master. No plugins or
// DLC load order inferred, no gameplay or fabricated fallback content.
PreviewResult preview_skyrim_master(const library::DataLibrary&);
PreviewResult preview_game_master(const library::DataLibrary&, const std::function<void(std::string_view)>& progress={});
}
