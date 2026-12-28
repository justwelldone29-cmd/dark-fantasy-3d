# Classic TES4 and TES5 world-space / cell interoperability (M1–M4)

**Scope:** this module is a C++20 technical reader and cell-streaming adapter for the user's future legally supplied classic Oblivion (2006) plugins. The earlier TES5 code and synthetic checks remain as regression coverage, not as the target game. It does not create an RPG, story, NPCs, or a runnable Oblivion game. Original synthetic format fixtures generated on demand are numerical protocol probes, not original game geography or assets. No original Oblivion or Skyrim data has been available to validate this implementation.

## Implemented and exercised

- A two-pass index over active form records, then child linking:
  - `WRLD`: ID, EDID, parent WNAM and optional default land/water DNAM floats.
  - `CELL`: EDID, DATA flags (1/2-byte layout), optional XCLC coordinates + hide-land flags (8/12 bytes), optional XCLW water height. Interior cells have FormID identity; exterior cells have an explicit worldspace/grid key. Ungridded exterior/persistent CELLs are separate and are **not** assigned invented coordinates.
  - `LAND`, `REFR` and `ACHR`: linked through the enclosing FormID-labeled GRUP (type 6; 8/9/10 cell-subgroups as a fallback). Worldspace comes from enclosing GRUP type 1, not ambient state/recent record. Unmapped children and duplicate grids/LAND are counted; precedence is deterministic.
- Ordered full-plugin FormID normalization: high byte of a raw plugin-local ID indexes that plugin's MAST list or self. Masters must already exist in the explicit ordered load list; case-insensitive ASCII basename matching. Last same-signature definition wins; deleted winners remain tombstones to prevent loading obsolete records. Same-plugin duplicate IDs, wrong master ordering, signature-changing overrides and unsupported local slots are rejected.
- LAND reads are lazy. VHGT must contain exactly a float offset, 1089 signed byte deltas (33×33), and three trailing bytes. Each row begins relative to the preceding row's first column, with successive columns relative to the prior column; height unit is 8 game units. VCLR (RGB8) and VNML (signed XYZ bytes) are retained when present and size-valid. No height data is substituted when VHGT is absent. `append_terrain_mesh` emits six indices per grid quad, up-facing triangles and actual VCLR or neutral white when unavailable. M2 also emits normalized signed VNML transformed into engine axes; without valid nonzero VNML it derives unit normals from decoded height differences (centred at interiors, one-sided at cell boundaries). Global TES XY planar UVs repeat at 140 game units (2 metres using the default convention). This diagnostic repeat is not the original LAND material/layer mapping.
- REFR/ACHR NAME base FormID, DATA (six floats: position XYZ and rotation XYZ), optional XSCL, record flags, cell subgroup and base status. Winning base MODL paths for REFR are exposed only as normalized relative `meshes/...nif` if a real MODL exists. Traversal, absolute or control-containing paths are refused by the data loader. ACHR records are indexed but **not** transformed into invented static actors. Base model lookups are cached within a cell read.
- Bounded nearest-first exterior streaming window, entirely synchronous for now: requested cells only, preflight reference-count and cell-count caps, configurable radius, and an LRU snapshot cache bounded by both cells and reference count. Missing cells produce no geometry. Snapshots returned as shared immutable objects may outlive eviction if held by the caller; callers should release them to uphold their own total-memory budget.
- Technical terrain-contact sampling from the *same* triangular grid as the emitted mesh, returning an optional imported height. This is a geometric query, **not** a rigid-body or character-physics implementation.
- Coordinate convention consistent with renderer: TES position (X,Y,Z up) -> engine (X,Z,-Y), scaled by configurable 70 game units/metre. 4096 game units per exterior cell, 128 per terrain vertex interval. This metre factor is an explicit working convention pending real-world compatibility validation. Placed mesh translation + scale supported; M2 also applies placement rotation to imported normals (not translation or uniform scale) while preserving UVs. Euler order/sign parity is still provisional and must be checked against legal game data.

## Public API and technical fixture

```cpp
#include "sky/world.hpp"
auto path = sky::world::write_probe_fixture(writable_directory);
auto index = sky::world::Index::build(sky::data::Plugin::open(path));
auto cell = index.load_cell(0x101);
sky::SceneFrame frame;
if (cell->terrain && cell->cell.grid)
    sky::world::append_terrain_mesh(*cell->terrain, *cell->cell.grid,
                                    frame, index.limits().game_units_per_meter);
// Expect 1089 terrain vertices and 6144 indices.
// Cell has REFR 0x104 -> STAT 0x103, model path meshes/test/probe.nif.
// That path is a protocol test only; the asset module creates the independent synthetic NIF.
```

`Index::build` also accepts an owning vector of parsed plugins in dependency-first load order. `find_exterior`, `ungridded_cells`, `load_cell`, `stream_window`, `sample_height`, `cache_stats` and `stats` expose technical data/counts. Geometry transforms for imported asset vertices use `transform_imported_vertices` when appropriate. Model paths are returned as data for a separately authorized asset reader; world import never opens them itself.

### M2 adjacent-cell format probe

```cpp
auto path = sky::world::write_terrain_probe_fixture(writable_directory);
auto index = sky::world::Index::build(sky::data::Plugin::open(path));
auto window = index.stream_window(sky::world::terrain_probe_world, {0,0}, 1);
sky::SceneFrame frame;
for (const auto& cell : window.cells)
    if (cell->terrain && cell->cell.grid)
        sky::world::append_terrain_mesh(*cell->terrain, *cell->cell.grid,
                                       frame,index.limits().game_units_per_meter);
// Exactly 9 imported CELL/LAND records; 9801 vertices and 55296 indices.
```

`sky_terrain_probe.esp` is a synthetic TES5 binary format test with one WRLD (`0x200`), nine exterior CELLs at `x,y ∈ [-1,1]`, and one LAND per cell. CELL ID is `0x201 + 2*((y+1)*3+(x+1))` and LAND ID is CELL ID + 1. Exterior block and sub-block grouping follows floor-divided negative/positive coordinates and signed packed grid labels, including cross-group neighbours. Each LAND carries actual DATA/VNML/VHGT bytes generated from the same deterministic scalar field. The reader decodes those bytes exactly as for other plugins; rendering does not procedurally regenerate or substitute a field. Quantized shared borders match for heights, normals, positions and UVs. The field includes broad varying slopes and a low basin to exercise geometry depth, interpolation, lighting and texture repeat; at the default units its footprint is approximately 175.54×175.54 m, engine X in [-58.51,117.03] m, Z in [-117.03,58.51] m and heights in [-6.74,43.20] m. No placed models, gameplay, NPCs, story or original Skyrim terrain are included. The fixture has no VCLR, so colour remains neutral, ready for a diagnostic texture from the renderer. It neither purports to be a complete game plugin nor has it been tested in the original game engine. The M1 one-cell fixture remains byte-unchanged.

### M3 compact ESM/BSA import and movement probe

```cpp
auto path = sky::world::write_location_probe_fixture(writable_directory);
auto index = sky::world::Index::build(sky::data::Plugin::open(path));
const auto window = index.stream_window(sky::world::location_probe_world,{0,0},1);
auto spawn = sky::world::to_engine_position(sky::world::location_probe_spawn_game_units);
if (const auto height = index.sample_height(sky::world::location_probe_world,spawn))
    spawn.y = *height;
// Render the nine loaded CELL/LAND records and their actual REFR/STAT MODL paths.
// The importer separately reads the original test NIF bytes from the companion BSA.
```

`sky_location_probe.esm` is a distinct original test input (master flag, form version 44) with WRLD `0x300`, the same nine-cell coverage as M2, CELL IDs `0x301 + 2*((y+1)*3+(x+1))`, and corresponding LAND IDs CELL+1. Three STAT base IDs and their imported asset paths are:

| Base ID | Normalized MODL |
|---|---|
| `0x320` | `meshes/test/boulder.nif` |
| `0x321` | `meshes/test/conifer.nif` |
| `0x322` | `meshes/test/shrub.nif` |

The ESM has exactly 184 temporary REFRs (33 boulders, 93 conifers and 58 shrubs), each a deterministic jittered sample position, actual NAME/DATA/XSCL subrecords, a unique FormID, 16 possible rotation angles and scale between 0.65 and 1.5. Every reference origin is on the decoded LAND surface, inside its own CELL. Models are original technical mesh byte vectors provided by `sky::assets`, packed by the integration probe into a BSA105; no original game assets are bundled and the world parser does not fetch files itself. Expected total static+terrain geometry with these three model fixtures is 62,241 vertices / 120,392 triangles (not including separate diagnostics or avatar). This is a bounded integration/placement fixture, not an actual tree/rock simulation or a new RPG.

The terrain's global shared scalar field adds a gently graded curved route through varying relief. All cells carry actual VNML, VHGT and VCLR bytes (LAND DATA flags bits 0/1). A warm VCLR strip indicates the route; this is a vertex-colour test, not real Skyrim terrain layer/dirt material support. Actual height queries use the imported triangular mesh for movement. Every shared edge matches the neighbouring LAND's position, height, normal, UV and color. The route is reserved from placed references by at least five native terrain sample intervals horizontally from its curved centre (~9.14m with the default units); there is still no obstacle collision/avoidance implementation here. The test camera/movement spawn is at TES game X=1408, Y=-2048, ground Z=472 (engine X≈20.114m, Y≈6.743m, Z≈29.257m), recommended initial yaw 0.5rad. Route sample-grid waypoints from spawn are `(11,-16), (20,0), (23,16), (18,32), (9,48)`; multiply by 128 game units per interval, convert TES Y to negative engine Z and query the decoded terrain for height. Host checks confirm the sampled route (straight interpolation between waypoints) has grade <0.35 and crosses cell boundaries. All M1/M2 fixture bytes remain unchanged.

### M4 classic Oblivion 2006 format compatibility

```cpp
auto path = sky::world::write_oblivion_probe_fixture(writable_directory);
auto index = sky::world::Index::build(sky::data::Plugin::open(path));
const auto window = index.stream_window(sky::world::oblivion_probe_world,{0,0},1);
auto spawn = sky::world::to_engine_position(sky::world::oblivion_probe_spawn_game_units);
if (const auto height = index.sample_height(sky::world::oblivion_probe_world,spawn))
    spawn.y = *height;
// For genuine classic LAND texture metadata, inspect cell->terrain->base_textures.
// A layer's optional diffuse_path is the winning LTEX's actual normalized ICON.
```

The separate `sky_oblivion_probe.esm` contains real classic **20-byte** TES4 record and GRUP headers, master flag, HEDR1.0, single-byte CELL DATA and eight-byte XCLC. It does not merely relabel a Skyrim plugin. It uses the same deterministic numeric M3 topology/positions so that rendering, coordinate and motion tests can be compared independent of the file-format version. The WRLD ID is `0x600`; CELL IDs `0x601 + 2*((y+1)*3+(x+1))`, LAND ID CELL+1, static bases `0x620/0x621/0x622` for the same three `meshes/test/...nif` paths. The classic integration uses new original NIF 20.0.0.5 mesh fixtures in a BSA v103, not Skyrim NIFs. There are nine cells, 184 static REFRs (33/93/58) and one additional LTEX; no original game assets, geography or gameplay.

- `Index::build` checks the data reader's `PluginHeader::format` and rejects mixed classic/TES5-family load orders (ordered MAST resolution and full FormIDs still apply to classic files). Classic WRLD metadata reads WNAM parent, CNAM climate FormID, NAM2 water FormID and one-byte DATA flags, rather than inventing TES5 DNAM defaults. The classic CELL branch reads DATA (one-byte), XCLC (two signed int32 coordinates), XCLW water height, XCCM climate and XCWT water type IDs if present. ACRE creature reference records are linked to cells and retain their base metadata, but never treated as static NIF shapes by this module. ACHR actor behavior remains similarly unsupported.
- The classic TES4 VHGT layout is the same 1096-byte, 33×33 signed-delta heightfield with 8-game-unit step scale and 4096-game-unit cell size. M4 uses the same height decoder and native-to-engine axes conversion. The 70 units/m working convention remains explicit; actual Oblivion in-game camera and physical metre/rotation parity need legal-data validation.
- Classic LAND texture metadata now retains four optional `base_textures` entries (BTXT), `overlay_textures` (ordered ATXT with VTXT 8-byte alpha samples, vertex index 0..288) and `texture_ids` (VTEX). BTXT/ATXT are 8-byte entries with normalized LTEX FormID, quadrant byte (0 low-Y/low-X, 1 low-Y/high-X, 2 high-Y/low-X, 3 high-Y/high-X), unknown byte and signed layer index. Winning classic LTEX `ICON` paths normalize under `textures/landscape/` when unrooted; already-rooted `textures/` spellings are retained, path traversal and missing/incorrect type/deleted LTEX yield no path. No guessing a default file name, no hidden asset reads. Base/overlay/alpha and VTEX counts are bounded by `Limits`.
- The M4 fixture has LTEX FormID `0x623` with ICON `technical\\leafy_grass.dds`; every cell's four actual BTXT entries reference it, making all 36 base-layer paths `textures/landscape/technical/leafy_grass.dds`. The central cell also contains a real ATXT and two VTXT alpha samples. Renderer base texture preview and old 2m diagnostic UV repeat do **not** implement original layer blending, normals/specular maps or true native texture density. OpenMW notes six repeats per quadrant (~12/cell) in observations of vanilla classic terrain; the 140-game-unit repeat used here is diagnostic photography scaling, not that rule.
- Our four fixture writers require an explicit writable directory. Existing files are reused only if byte-exact and regular; unknown content/symlinks are refused. M1–M3 bytes remain unchanged in this separate checkout.

## Test evidence

Host compilation and runtime:

```bash
g++ -std=c++20 -O2 -Wall -Wextra -Wpedantic -I include \
  tests/test_world.cpp src/world/*.cpp src/data/data.cpp -lz -o /tmp/test-world
/tmp/test-world
```

171 assertions passed on synthetic binary records only (77 original M1 checks + 49 M2 checks + 24 M3 checks + 21 M4 classic checks), covering:
- signed gradient decoding, row boundaries, malformed/overflow height offsets;
- coordinate conversion, negative/rounded boundary cells, mesh counts/winding/colors;
- piecewise triangle height queries and no invented terrain;
- real data-loader integration, FORM IDs, groups, one exact synthetic fixture;
- two-plugin master order and overrides, deleted LAND, normalized mesh paths, missing base, ACHR distinction;
- interior/exterior/ungridded CELL, unresolved child association, LRU/budget caps, invalid input and path traversal;
- refusal of ESL/light plugins, malformed load order, and excessive index/radius/mesh budgets.
- all nine M2 imported terrain cells, correct signed negative block labels, strict total triangle/vertex counts, expected world/height bounds, and no fabricated outside cells;
- exactly matching all 33 samples across each of the 12 shared cell edges (position, height, normal, texture UV and neutral colour); decoded VNML, derived and rotated normals, world texture repeat, bounded stream/cached cells and immutable caller-retained snapshots.
- M3 master flag, HEDR record/group count and next ID, nine imported exterior terrain cells and all 184 distinct reference IDs, expected model paths, counts, scale/yaw, parent cell and exact surface height; adjacent borders including VCLR, clear route and grade/height samples, spawn, and bounded 12-reference stream.
- M4 classic HEDR1.0 / 20-byte records and GRUPs, 208 records / 30 groups, classic CELL layout, WRLD fields, numeric height/normal/ref parity with M3 across nine cells, all 36 classic BTXT/LTEX paths, VTEX, ATXT/VTXT, MAST-based winning LTEX overrides, ACRE base metadata without static actor rendering, unsafe LTEX path rejection, mixed game format rejection and layer/alpha budgets.

AddressSanitizer + UndefinedBehaviorSanitizer passed all 171 assertions with `ASAN_OPTIONS=detect_leaks=0`. LeakSanitizer could not run under this sandbox (ptrace restriction), so a leak check is not claimed. The M4 host integration command `build/host/skyprobe --oblivion-location-test /tmp/oblivion-world-m4-integration` separately passed 3/3 checks, importing 184/184 actual classic BSA103 legacy NIF references, 9 TES4 LAND cells and the CC0 DDS into 62,241 vertices / 120,392 triangles with a valid frame and live height callback. This is host evidence; Android execution/render behavior and original-game compatibility are **not** established by these tests.

## Known gaps / next integration

- ESL / light-plugin compact FormIDs, FE dynamic-space handling, runtime IDs, save-file load order and plugins with unsupported format versions are not implemented. Proper load order selection, master-extension rules, partial records, injected forms and nuanced override semantics still need legal-data validation. The adapter does not authorize or acquire game resources.
- Special edge cases such as CELLs missing XCLC outside the persistent-world case are not inferred from exterior block/subblock labels. WRLD parent inheritance, OFST table, worldspace fixed dimensions, LOD records, water rendering, encounter zones, regions, lighting, image-space, fog and weather remain unsupported.
- Classic LAND BTXT/ATXT/VTXT/VTEX and LTEX paths are retained for actual resource loading, but layer blending, material properties, texture normal/specular maps, holes/quad masks, LOD, distant land and spatial batching are not implemented. Single-layer diagnostic planar UVs are not original material rendering. M2 imports VNML into vertices; actual renderer lighting is separately tested by that component. No general seam reconciliation is implemented for real-world cells with inconsistent source normals/heights or missing VNML on shared edges (where one-sided fallback normals may differ). M2/M3/M4 specific synthetic shared edges are exact. Height sampling uses this exact technical triangulation and does not claim the original engine's diagonal parity.
- REFR/ACHR/ACRE enable parents, ownership, teleport links, linked refs, classic scripts/Papyrus, complex actor construction, armor/weapons, dynamic state, classic PGRD path grids/TES5 NAVM, Havok collision/animation/constraints, SpeedTree `.spt` foliage and game rules are not interpreted. Initial-disabled and persistent status are metadata for downstream systems, not fully simulated.
- Worldspace persistent/ungridded cells are exposed separately; their references have not yet been partitioned into spatial stream buckets. Interior-to-exterior traversal and asynchronous loading/unloading are future work. No Skyrim frame rate, original assets, original gameplay, or playable Android port has been verified.

## Format references (facts only)

The reader is original C++20. No upstream implementation files or assets are copied; open-source projects are cited for independently documented on-disk fields.

- [OpenMW ESM4 LAND declarations](https://github.com/OpenMW/openmw/blob/master/components/esm4/loadland.hpp), [LAND reading](https://github.com/OpenMW/openmw/blob/master/components/esm4/loadland.cpp), and [terrain height decoding](https://github.com/OpenMW/openmw/blob/master/components/esm/esmterrain.cpp): 33×33, signed deltas, 8-unit heights. [Project license: GPL-3.0](https://github.com/OpenMW/openmw/blob/master/LICENSE).
- [OpenMW ESM4 CELL reader](https://github.com/OpenMW/openmw/blob/master/components/esm4/loadcell.cpp) and [REFR reader](https://github.com/OpenMW/openmw/blob/master/components/esm4/loadrefr.cpp): XCLC, DATA, XCLW, NAME and XSCL layouts. Same project/license.
- [Wrye Bash Skyrim record declarations](https://github.com/wrye-bash/wrye-bash/blob/dev/Mopy/bash/game/skyrim/records.py): WRLD WNAM/DNAM and cell-child record relationships. [Project license](https://github.com/wrye-bash/wrye-bash/blob/dev/LICENSE.md).
- [xEdit scripting reference](https://github.com/TES5Edit/docs/blob/master/13-Scripting-Functions.html): child group lookup, type 9 temporary CELL subgroup. Only used as format corroboration.
- [Wrye Bash LAND subrecord flags](https://github.com/wrye-bash/wrye-bash/blob/dev/Mopy/bash/brec/common_subrecords.py) and [xEdit worldspace landscape example](https://github.com/TES5Edit/xedit-backup/blob/master/Edit%20Scripts/Worldspace%20copy%20landscape.pas): DATA bit 0 for normals/height and block/subblock hierarchy corroboration. No source was copied.
- [Wrye Bash Oblivion record declarations](https://github.com/wrye-bash/wrye-bash/blob/dev/Mopy/bash/game/oblivion/records.py): classic CELL layout, ACRE, classic LAND VTEX and LTEX ICON. [OpenMW ESM4 WRLD reader](https://github.com/OpenMW/openmw/blob/master/components/esm4/loadwrld.cpp) and [LAND format declarations](https://github.com/OpenMW/openmw/blob/master/components/esm4/loadland.hpp): WRLD WNAM/CNAM/NAM2/DATA, 1096-byte VHGT, quadrant/alpha metadata and native repeat observations. [xEdit classic definitions](https://github.com/Sharlikran/xEdit/blob/master/wbDefinitionsTES4.pas) and [xEdit asset manager](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Build/Edit%20Scripts/Assets%20manager.pas) corroborate classic quadrant order and LTEX ICON resource-directory convention. These are independently used format facts, no copied implementation or copyrighted game data.

