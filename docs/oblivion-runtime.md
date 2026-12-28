# M4 classic Oblivion (2006) runtime interoperability

This separate checkout retains the generic native C++/Vulkan and diagnostic movement foundations of the earlier engine, while adding classic TES IV file-format support. Oblivion compiled scripts are **not Papyrus**. The earlier `runtime.hpp` PEX types/tests are legacy Skyrim compatibility code; they must never be treated as Oblivion script execution. No protected game code, script source, save file or resource has been downloaded or bundled. All newly written fixture bytes are invented for technical testing.

## Classic plugin framing and script metadata

The data reader now detects 20-byte classic record/GRUP framing from HEDR at offset 20 of the initial TES4 record, while retaining the later 24-byte framing at offset 24. It exposes `data::PluginHeader::format` and `header_size()`, and rejects missing/ambiguous first signatures instead of guessing. For detailed parser guarantees and the independent 65-check plugin suite, see `data.md`.

`runtime::inspect_oblivion_script(plugin, record_index)` reads a selected `SCPT` record from a classic 20-byte plugin. Deleted records return only their original raw FormID and deleted status. Other record types and later plugin framing are rejected. The equivalent `inspect_oblivion_script_payload()` accepts an already validated `data::RecordPayload`. Both return metadata only, never invoke or disassemble compiled bytes:

| Subrecord | M4 support |
|---|---|
| `EDID` | Bounded NUL-terminated editor identifier |
| `SCHR` | Exact 20-byte classic little-endian header: unused word, declared reference count, compiled byte count, fourth raw variable field, and 32-bit script type (known wire values 0 object, 1 quest, 0x100 magic effect). |
| `SCHD` | Retained as an opaque legacy header presence/byte count; no interpretation. |
| `SCDA` / `SCTX` | Presence and byte counts of compiled script/source; contents are not returned, copied into result, disassembled, or executed. |
| `SLSD` + `SCVR` | Exact 24-byte local-variable record with raw variable index and raw flag/padding word, plus adjacent bounded variable name. |
| `SCRO` / `SCRV` | Ordered typed table of raw FormID references and local-variable indices, each exactly 4 bytes; no FormID fixup or object resolution. |
| Other fields | Counted as unknown, not interpreted or reconstructed. |

Declared compiler counts are diagnostic metadata rather than trusted allocation sizes. `compiled_and_reference_counts_match` compares the actual compiled length and total decoded reference count. Public implementations disagree on whether the fourth SCHR word denotes variable count or last index; we preserve its raw value as `variable_field` and expose independent `variable_field_equals_local_count` and `variable_field_equals_max_index` observations, with no silent semantic assumption. Unsupported legacy layouts, malformed duplicates, inconsistent local-variable pairs, out-of-bounds fields, missing header and resource limits report explicit errors. A stale compiler count does not itself mean a structurally unreadable record.

Default inspection limits: 16 MiB decoded payload, 262144 fields, 65536 locals/references each, 1024 bytes per copied name, 8 MiB each for source/compiled fields. Underlying compressed-record expansion is first constrained by the plugin data limits, then the inspection cap. `ParseError` covers classic script structure/inspection issues; lower-level file read/decompression failures remain `data::DataError`.

Example with user-authorized data (not bundled):

```cpp
#include "sky/data.hpp"
#include "sky/runtime.hpp"

auto plugin = sky::data::Plugin::open(local_legal_oblivion_esm);
if (plugin.header().format == sky::data::PluginFormat::Oblivion) {
    for (std::size_t i = 0; i < plugin.records().size(); ++i) {
        if (plugin.records()[i].type != sky::data::fourcc("SCPT")) continue;
        auto metadata = sky::runtime::inspect_oblivion_script(plugin, i);
        // Inventory raw IDs, metadata counts and unsupported layouts only.
        // There is no classic script VM in this milestone.
    }
}
```

This scope does not include script opcodes, an interpreter or compiler, script event execution, quest/dialogue logic, reference binding, OBSE/xOBSE, or embedded result scripts in other record types. The next step is a parse-only inventory of user-supplied legal data, then an independently designed bounded classic VM with verified opcodes and typed world/native bindings. Do not execute unknown original bytecode or return fabricated native success values.

## Classic Oblivion ESS recognition

`runtime::inspect_oblivion_ess(span, Limits)` recognizes `TES4SAVEGAME` (not `TESV_SAVEGAME`), reads major/minor, header version and declared byte size, save number, level, declared screenshot-size field and RGB dimensions. It skips player/location strings and timestamps without retaining them. The declared header length covers the metadata after its size word plus screenshot; the parsed screenshot extent is checked against dimensions (`width × height × 3` with bounded multiplication), input size and configured metadata/screenshot limits. It reports `masters_offset` immediately after the screenshot without parsing that list or later state. The raw screenshot size field is exposed without assuming its undocumented variant interpretation. No screenshot pixels, master names, character data, decompression or game state are decoded; no writing or save restoration is possible. Format recognition does not establish support for all versions, consoles or Oblivion Remastered.

## Verification

- `test_oblivion_plugin`: 65/65 classic-framing checks, independent `ESM` header/record/GRUP writer with no game bytes, one 24-byte regression fixture, all truncated first-header prefixes, descriptor lifetime and malformed/compressed payload tests.
- `test_oblivion_runtime`: 136/136 checks; independent SCPT subrecord fixtures, actual classic plugin SCPT records including zlib and deletion, mismatched declared reference count, raw variable metadata, duplicate/subrecord/name and byte/count bounds, classic ESS metadata and every truncated header prefix, screenshot integer bounds, wrong magic/length errors. Artificial compiled bytes are uninterpreted fixture markers and contain no genuine script code.
- Together: 201 M4-specific host assertions in strict C++20 standalone builds (`-Wall -Wextra -Wpedantic -Werror`). Prior M1–M3 runtime and 24-byte format tests remain regression coverage. Neither these host assertions nor an ARM64 APK compile establish physical-device behavior or that Oblivion starts/runs.

## Technical sources and licenses

Independent implementation based on published interoperability facts; no external source code, fixtures or binary assets included:

- [OpenMW `6624b6b9355a58d3f6f79a629c9694d904dc1b3c` ESM4 reader and script records](https://github.com/OpenMW/openmw/tree/6624b6b9355a58d3f6f79a629c9694d904dc1b3c/components/esm4): `reader.hpp`, `reader.cpp`, `script.hpp`, `loadscpt.hpp`, `loadscpt.cpp`, all zlib-style notices in reviewed files. Classic framing, header sizes and script identifiers/layout cross-check.
- [TES5Edit/xEdit `87d4e515ac1496f0e68546e372e64a71d85a611d` classic record definitions](https://github.com/TES5Edit/TES5Edit/blob/87d4e515ac1496f0e68546e372e64a71d85a611d/Core/wbDefinitionsTES4.pas), MPL-2.0. Classic `SCHR` 32-bit type, reference forms, `SLSD` variable field and names.
- [Wrye Bash `6b34d6bdccd6ec4d2e93479f34b330aa43376e92` Oblivion records](https://github.com/wrye-bash/wrye-bash/blob/6b34d6bdccd6ec4d2e93479f34b330aa43376e92/Mopy/bash/game/oblivion/records.py) and [classic save headers](https://github.com/wrye-bash/wrye-bash/blob/6b34d6bdccd6ec4d2e93479f34b330aa43376e92/Mopy/bash/bosh/save_headers.py), GPL-3.0-or-later notices. SCHR variable-index ambiguity, classic save magic, byte ordering/field widths and header extent were consulted as facts. No Wrye Bash parser code is copied or linked.

These open projects are research references only; no license or reference establishes permission to redistribute proprietary Oblivion game data. The user must supply their own legally obtained original installation resources for later compatibility validation.

Both M4 suites also passed AddressSanitizer + UndefinedBehaviorSanitizer: 65/65 plugin and 136/136 runtime assertions (LeakSanitizer disabled because this managed execution environment prevents its process inspection). Production source is frozen for integration.
