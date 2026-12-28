# Native Skyrim data layer — M0

The data module is an original, read-only C++20 implementation for little-endian PC Skyrim-family files. It contains no commercial game resources and does not search for or download them. It is intentionally an interoperability layer, not a claim that the original game engine runs.

## Supported and verified against synthetic data

* **TES4/ESP/ESM/ESL framing**: 24-byte record and GRUP headers, preorder traversal, bounded nested group scopes, labels and group types, parent group ordinals, raw FormID and structural offsets, record flags and form versions.
* **TES4 metadata**: HEDR float version, record count metadata and next object ID; ordered MAST names; master, localized and light flags. A structurally usable test plugin without HEDR can still be indexed, flagged by `has_hedr == false`; actual game data will have a HEDR.
* **Lazy record payloads**: index only headers, read a selected record by ordinal; parse raw subrecord spans, preserve unrecognized types, understand XXXX 32-bit extended lengths; decode records with the 0x00040000 zlib-compressed flag using the stream's 4-byte uncompressed-size prefix. Exact decompressed size and consumption are checked.
* **PC BSA 104/105**: read archive metadata, folder records (16 bytes for 104, 24 bytes for 105), sequential folder blocks and filename table; index entries by normalized path and retain original file/folder hashes and physical offsets. Folder offsets in valid archives may express the sequential block position plus the filename-table length; this reader also tolerates direct offsets, and reports other in-bounds advisory offsets via `noncanonical_folder_offsets`. It never uses an untrusted folder pointer to skip checks.
* **Asset reads**: apply archive-default compression XOR the per-file compression toggle; safely skip embedded name prefixes; return raw or decompressed bytes. Version 104 uses zlib. Version 105 uses a small original LZ4 standard-frame reader, supporting independent and linked blocks, raw blocks, frame descriptor checksum, optional content size and optional block/content checksums. The LZ4 reader bounds every literal, match and overlapping copy.
* **Name-less BSA lookup**: named entries take precedence. Unnamed entries can be looked up by the standard PC path-hash pair; a collision is refused rather than silently selecting an entry. Unnamed metadata does not invent a filename. Actual game files are not included.

## Integration API

```cpp
#include "sky/data.hpp"
using namespace sky::data;
auto p = Plugin::open("user-provided-Data/Example.esm");
for (size_t i = 0; i < p.records().size(); ++i) {
    const auto& r = p.records()[i];
    if (r.type == fourcc("CELL")) {
        auto body = p.read_record(i);
        if (const auto* field = body.find(fourcc("XCLC"))) {
            const auto v = body.view(*field); // valid while body lives
            // The world layer interprets the typed CELL coordinate fields.
        }
    }
}
auto a = BsaArchive::open("user-provided-Data/Example.bsa");
if (auto i = a.find("textures/example.dds")) {
    auto bytes = a.read(*i); // in memory; no extraction into a filesystem path
}
```

Record and group arrays are stable in preorder; `no_group` marks root ancestry. `Subrecord::offset` indexes the uncompressed payload after its field framing. Raw FormIDs and master order are exposed; full load-order resolution and typed field semantics belong to the world/record database above this layer. `DataError` contains an error kind and byte offset. In decompressed records, the diagnostic offset denotes the record's payload origin plus position in the decoded body, not a physical compressed-file position.

`normalize_asset_path` canonicalizes slash direction and ASCII case, rejecting absolute/traversal paths, empty components, control characters, drive prefixes and ambiguous trailing spaces/dots. This module does not write archive paths to disk, execute scripts, or trust master filenames as paths. Files are read with explicit file-length checks, group/container checks, data count/depth/name caps and individual record/entry byte caps (`Limits`). Metadata budget includes logical index/table/name allocations; container capacity and allocator overhead are additional. Use tighter limits as needed on memory-constrained devices. Reopen after any external edit; length and selected record/header identity checks catch common stale indexes, but are not an authentication or whole-file integrity mechanism.

## How to verify

On Linux with a C++20 compiler and zlib development headers:

```sh
g++ -std=c++20 -Wall -Wextra -Wpedantic -Wconversion -I include \
  src/data/data.cpp tests/test_data.cpp -lz -o /tmp/sky_test_data
/tmp/sky_test_data
```

The tests generate all plugin/BSA contents locally. LZ4 reference frames embedded in the tests were produced by installed liblz4 1.10.0 from invented short byte strings and a synthetic linked multi-block input; the engine does not link liblz4. `include/sky/data_fixture.hpp` provides small reusable uncompressed plugin and archive fixtures for integration probes. Native Android builds need the NDK C++20 runtime and `-lz` only. No NDK execution or actual Skyrim game-file test is claimed by this module's host suite.

## Deliberate limitations

* This is a read-only structural reader, not the original Creation Engine, and it has not been validated against actual installed Skyrim Data files. No support is claimed for all record semantics, merged overrides, light-plugin FE serialization, localized string tables, save compatibility, NIF/Havok or Papyrus here.
* Earlier 20-byte Oblivion record headers, older archive versions, Fallout BA2/BTDX and big-endian Xbox layouts are outside scope.
* Version-105 archives must use regular LZ4 frames, without external dictionaries, concatenated/skippable or legacy frames. Such inputs produce a descriptive unsupported/malformed error. More codecs/layouts may be evaluated only using licensed local game data or original synthetic fixtures.
* Attachment, resource and loose-file overlays are higher-level policy; this module accepts explicit user-authorized filesystem paths only. Parsed data stays on this device unless separately authorized.

## Technical references and licensing

Independent implementation based on public format descriptions. No OpenMW or other archive-tool source code was copied or linked.

* [Bethesda Modding Library, plugin records and groups](https://baddogskyrim.github.io/BethesdaLibrary/file-formats/plugins/) — community format research for 24-byte framing, record metadata, grouping and extended/compressed subrecords.
* [BSA Browser author's archive format notes](https://github.com/AlexxEG/BSA_Browser/wiki/BethesdaSoftworksArchive-(BSA)) — format variants, flags, name tables and hashing. [BSA format reference](https://fileformats.org/data/archive/bsa/) — independently documented sequential blocks and folder offset conventions.
* [OpenMW's compressed BSA reader](https://github.com/OpenMW/openmw/blob/master/components/bsa/compressedbsafile.cpp) (GPL-3.0) — factual cross-check of PC archive versions, folder table width, compression toggle, embedded names and zlib/LZ4 frame selection. This engine does not incorporate the GPL implementation.
* [Official LZ4 frame specification](https://github.com/lz4/lz4/blob/dev/doc/lz4_Frame_format.md) and [block specification](https://github.com/lz4/lz4/blob/dev/doc/lz4_Block_format.md) — algorithms and byte layout only; original bounded decoder in this project.
* [xxHash algorithm specification](https://github.com/Cyan4973/xxHash/blob/dev/doc/xxhash_spec.md) — XXH32 algorithm used for LZ4 checksums (no linked xxHash library).
* [zlib manual](https://zlib.net/manual.html) — zlib API and zlib license; zlib is the only external native dependency of this data module.
