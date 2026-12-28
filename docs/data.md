# Native TES4/TES5 data layer — M0–M4

The data module is an original, read-only C++20 implementation for little-endian PC classic Oblivion and Skyrim-family file framing. It contains no commercial game resources and does not search for or download them. It is intentionally an interoperability layer, not a claim that either original game engine runs.

## Supported and verified against synthetic data

* **TES4/ESP/ESM framing**: classic Oblivion 20-byte or later 24-byte record and GRUP headers, auto-detected from the first TES4 HEDR signature at offset 20/24; ambiguous, missing or compressed main headers are refused. Preorder traversal, bounded nested group scopes, labels and group types, parent group ordinals, raw FormID and structural offsets, record flags and form versions (zero for classic 20-byte records, where those trailing fields do not exist). `PluginHeader::format` and `header_size()` expose framing; 24-byte framing alone does not identify a specific later game.
* **TES4 metadata**: required HEDR float version, record count metadata and next object ID; ordered MAST names; master flag, plus localized/light flags only for later framing. No classic script or world semantics are inferred solely from record flags.
* **Lazy record payloads**: index only headers, read a selected record by ordinal; parse raw subrecord spans, preserve unrecognized types, understand XXXX 32-bit extended lengths; decode records with the 0x00040000 zlib-compressed flag using the stream's 4-byte uncompressed-size prefix. Exact decompressed size and consumption are checked.
* **PC BSA 103/104/105**: read archive metadata, folder records (16 bytes for 103/104, 24 bytes for 105), sequential folder blocks and filename table; index entries by normalized path and retain original file/folder hashes and physical offsets. Folder offsets in valid archives may express the sequential block position plus the filename-table length; this reader also tolerates direct offsets, and reports other in-bounds advisory offsets via `noncanonical_folder_offsets`. It never uses an untrusted folder pointer to skip checks.
* **Asset reads**: apply archive-default compression XOR the per-file compression toggle; safely skip embedded name prefixes; return raw or decompressed bytes. Versions 103 (classic Oblivion) and 104 use zlib; version 103 preserves the raw 0x100 flag but never consumes an embedded-name prefix because that layout was introduced later. Version 105 uses a small original LZ4 standard-frame reader, supporting independent and linked blocks, raw blocks, frame descriptor checksum, optional content size and optional block/content checksums. The LZ4 reader bounds every literal, match and overlapping copy.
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

## M2: multi-resource archive fixture

`sky::data::fixtures::make_test_archive` accepts a vector of `ArchiveFile { std::string path; Bytes bytes; }`, writes a deterministic, named, uncompressed BSA103, BSA104 or BSA105, and returns its binary bytes. For example:

```cpp
#include "sky/data_fixture.hpp"
#include "sky/assets.hpp"
auto bytes = sky::data::fixtures::make_test_archive({
    {"meshes/test/probe.nif", sky::assets::make_test_nif()},
    {"textures/technical_fixture.dds", sky::assets::make_test_dds()}
}, 105);
sky::data::fixtures::write_test_file("TechnicalResources.bsa", bytes);
```

Paths normalize to lowercase ASCII and slash-separated lookup keys; the archive uses backslashes in serialized nested folder names. Members are sorted by standard folder/file hash order, so input order does not change archive bytes. Root-level resources, nested folders, zero-length members, an empty archive, and several resources sharing one folder are supported. Duplicate normalized paths and hash collisions fail explicitly. Folder names (including their NUL) fit the on-disk byte-sized length; hash stems fit their byte-sized length. All counts/lengths and payload offsets fit the BSA representations before serialization. Whole generated output is capped to 256 MiB in memory; the optional third `Limits` argument can impose tighter file, count, metadata, path and per-entry limits. The legacy `make_test_bsa()` fixture remains unchanged. This helper is for invented interoperability tests, not packaging a user's installed Data directory or distributing game resources. The BSA tests verify path, hash, offset and raw payload roundtrips; parsing of NIF/DDS contents is a separate asset-layer responsibility.

## M2: seekable descriptor data source (Android SAF boundary)

The same parsers now accept a borrowed readable descriptor on POSIX/Android:

```cpp
// fd comes only from an explicitly authorized file selection (for example,
// a ParcelFileDescriptor returned by Android's Storage Access Framework).
auto p = sky::data::Plugin::open_fd(fd, "Example.esm", limits);
// Or: auto a = sky::data::BsaArchive::open_fd(fd, "Example.bsa", limits);
// The caller remains responsible for closing its original descriptor.
```

`open_fd` retains its own CLOEXEC duplicate using `F_DUPFD_CLOEXEC`; copies of the parser share that retained handle, and its final owner closes it. `pread` never mutates the caller's file position; lazy record/asset reads still work after closing the original FD. The basename is metadata only and is never reopened as a local path. File length is measured again via `fstat` for lazy reads; selected header and stale-size checks remain in effect. Neither the parser nor the fixture reader writes to these descriptors. Readable regular files with known length are supported; pipes/non-regular descriptors and write-only handles fail before reading payloads. Some document providers are nonseekable, or may block on I/O; no fallback copying, permission bypass, automatic provider download or universal Android-provider support is claimed. The host suite verifies descriptor lifetime, independent cursor, unlinked path access via the retained authorized handle, malformed names, limits and failure modes. Android framework integration and physical-device tests are separate from this host validation.

## Deliberate limitations

* This is a read-only structural reader, not the original Creation Engine, and it has not been validated against actual installed Skyrim Data files. No support is claimed for all record semantics, merged overrides, light-plugin FE serialization, localized string tables, save compatibility, NIF/Havok or Papyrus here.
* Archive versions earlier than 103, Fallout BA2/BTDX and big-endian Xbox layouts are outside scope.
* Version-105 archives must use regular LZ4 frames, without external dictionaries, concatenated/skippable or legacy frames. Such inputs produce a descriptive unsupported/malformed error. More codecs/layouts may be evaluated only using licensed local game data or original synthetic fixtures.
* Attachment, resource and loose-file overlays are higher-level policy; this module accepts explicit user-authorized filesystem paths or readable seekable descriptors only. Parsed data stays on this device unless separately authorized.

## Technical references and licensing

Independent implementation based on public format descriptions. No OpenMW or other archive-tool source code was copied or linked.

* [OpenMW ESM4 reader, commit `6624b6b9355a58d3f6f79a629c9694d904dc1b3c`](https://github.com/OpenMW/openmw/tree/6624b6b9355a58d3f6f79a629c9694d904dc1b3c/components/esm4) — `reader.hpp` and `reader.cpp`, zlib-style notices on reviewed files. Factual cross-check for the classic 20-byte record/GRUP layout and HEDR framing discriminator. No OpenMW source is copied or linked.
* [Bethesda Modding Library, plugin records and groups](https://baddogskyrim.github.io/BethesdaLibrary/file-formats/plugins/) — community format research for 24-byte framing, record metadata, grouping and extended/compressed subrecords.
* [BSA Browser author's archive format notes](https://github.com/AlexxEG/BSA_Browser/wiki/BethesdaSoftworksArchive-(BSA)) — format variants, flags, name tables and hashing. [BSA format reference](https://fileformats.org/data/archive/bsa/) — independently documented sequential blocks and folder offset conventions.
* [OpenMW's compressed BSA reader](https://github.com/OpenMW/openmw/blob/master/components/bsa/compressedbsafile.cpp) (GPL-3.0) — factual cross-check of PC archive versions, folder table width, compression toggle, embedded names and zlib/LZ4 frame selection. This engine does not incorporate the GPL implementation.
* [Official LZ4 frame specification](https://github.com/lz4/lz4/blob/dev/doc/lz4_Frame_format.md) and [block specification](https://github.com/lz4/lz4/blob/dev/doc/lz4_Block_format.md) — algorithms and byte layout only; original bounded decoder in this project.
* [xxHash algorithm specification](https://github.com/Cyan4973/xxHash/blob/dev/doc/xxhash_spec.md) — XXH32 algorithm used for LZ4 checksums (no linked xxHash library).
* [zlib manual](https://zlib.net/manual.html) — zlib API and zlib license; zlib is the only external native dependency of this data module.

## M4 classic Oblivion BSA103 validation

The same read-only archive index, normalized path/hash lookup and bounded extraction now support PC BSA103. Synthetic tests include canonical multi-folder 16-byte records, named and hash-only resources, zlib and XOR-compression toggles, raw and empty members, and the obsolete embedded-name flag. `make_test_archive(files, 103)` and `make_test_bsa(103)` generate only invented resources. No original Oblivion archives were downloaded or used. Actual game-file compatibility requires later testing of the user’s own legally provided data.

## M4 classic Oblivion plugin framing validation

`tests/test_oblivion_plugin.cpp` independently writes classic 20-byte headers and verifies **65 assertions**: classic HEDR 0.8/1.0, nested groups, raw FormIDs, master dependencies, classic absence of form versions, lazy records, zlib and extended fields, limit and overflow/extent rejection, all truncated first-header prefixes, descriptor lifetime and stale header detection, plus a 24-byte regression fixture. Original installation files were not fetched or used. `Plugin::read_record()` re-reads only the detected record-header width and rejects stale header changes. The structural API is deliberately game-agnostic above framing; classic SCPT inspection is documented separately in `oblivion-runtime.md`.

## M4.1 shared plugin indexes

Record/group/header metadata in a successfully opened `Plugin` is immutable shared storage. Copies (such as the catalog master passed to the world index) share it rather than allocate duplicate arrays. The existing const accessors and bounded lazy read semantics remain unchanged. `metadata_bytes()` on Plugin/BsaArchive provides an estimated retained allocation size for library budgets, not a process memory measurement.
