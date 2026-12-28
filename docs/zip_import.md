# M4 — private ZIP import of user-selected Skyrim or classic Oblivion Data

The ZIP boundary supports a ZIP of an entire legally owned Skyrim or classic Oblivion installation, not only a Data-only archive. It never searches for game downloads, executes installers or game binaries, or includes imported files in the APK. The result is a new, app-private Data directory; it is not proof of full game compatibility.

## API and ownership

```cpp
#include "sky/zip_import.hpp"
using namespace sky::zipimport;
Limits limits;
Result result = import_fd(borrowed_fd, app_private_imports_directory, limits,
    [](const Progress& p) { /* p.bytes_done / p.bytes_total */ },
    []() { return false; /* cancellation flag */ });
// result.data_directory points to a new import-XXXXXX/Data.
// result.game and result.master_filename identify the parsed master family.
// The caller remains responsible for closing borrowed_fd.
```

The native parser duplicates the read-authorized, seekable regular-file descriptor with close-on-exec and uses bounded `pread`. The original cursor is unchanged, and the duplicate is closed when the operation completes. Pipes or unknown-size/non-regular provider handles are refused; no implicit cloud download or permission workaround is implemented. Android document-provider setup, cancellation and threading are the caller's responsibility. Import is a blocking operation; run on a worker thread. Progress is based on selected uncompressed bytes/files, throttled to approximately five callbacks per second plus start and completion. Cancellation is checked during ZIP indexing and each extraction chunk, and immediately before and after the bounded master-plugin verification pass. A blocked provider read or the individual master index pass cannot be interrupted by this callback until it returns.

## Supported ZIP framing and selection

* ZIP32 and single-disk ZIP64 central directory/end records, including 64-bit local offsets/sizes, local ZIP64 extra fields, and optional signed/unsigned data descriptors. Stored and raw-deflate methods supported for selected members; no encryption, split archives, unsupported flags, or exotic compression methods for selected resources.
* The complete central directory and local header ranges are validated before extraction. No duplicate case-normalized/slash-normalized paths, path traversal, absolute paths, drive names, symlinks, reparse points, special files, file/parent conflicts or overlapping members. Unknown ZIP extra fields are bounded and ignored, not interpreted as paths. Filenames are byte strings with ASCII case normalization; Unicode case/normalization equivalence is not inferred.
* Exactly one non-directory `Skyrim.esm` or `Oblivion.esm` (case-insensitive basename) must occur anywhere in the archive. Its containing directory is the imported Data root. Mixed game masters or multiple copies are refused. Before commit the bounded native Plugin parser indexes the master and verifies that its detected framing (20-byte classic Oblivion or 24-byte Skyrim family) matches the selected basename. `Result.game` and `master_filename` report that verified family, not authenticity or a distinction between every Skyrim edition.
* Selected files are top-level `.esm`, `.esp`, `.esl`, `.bsa`; loose `meshes` `.nif`/`.hkx`/`.kf`/`.egm`/`.tri`, `textures` `.dds`, `scripts` `.pex`, `strings` `.strings`/`.dlstrings`/`.ilstrings`, `sound` `.wav`/`.xwm`/`.fuz`/`.lip`/`.mp3`/`.ogg`, `music` `.wav`/`.xwm`/`.mp3`/`.ogg`, `seq` `.seq`, `interface` `.swf`/`.gfx`/`.txt`, and `menus` `.xml` under that root. Some are reserved for later compatibility work, not currently executed or decoded. All `.exe`, `.dll`, other installation files and unsupported loose data are skipped. Nested compressed archives are not unpacked by this ZIP importer. BSA contents are interpreted separately by the native archive reader. Only selected members' payloads are CRC-checked/decompressed; skipped payloads are not read or executed.
* Defaults: 128 GiB ZIP size, 96 GiB total extracted data, 16 GiB per entry, 128 MiB directory/index budget, 250,000 entries, 1,024-byte path and 64-component depth. These caps can be lowered. Files stream in 256 KiB chunks, and raw deflate is bounded by the declared size. Every selected member must produce exactly its declared bytes, match CRC32, and finish without extra compressed bytes. Available private storage is checked before extraction. CRC is corruption detection, not a cryptographic signature.

## Staging and failure semantics

The caller provides a trusted app-private imports directory (created if needed). A new owner-private `.staging-XXXXXX/Data` tree receives the selected files. Files are created exclusively without following a final-component symlink, never inherit ZIP executable permissions, and are flushed before closing. The archive itself is never rewritten. Once extraction succeeds, the selected descriptor's length/identity/change time is rechecked, and the complete Data tree is renamed into a separately generated unique `import-XXXXXX/Data`. Existing imports are never replaced. Ordinary extraction errors, CRC failures and cancellation unwind and remove this attempt's staging; abrupt process or device termination can leave an orphan staging directory and is not an atomic durability guarantee. No previous imported tree is removed automatically.

## Verification

```sh
g++ -std=c++20 -Wall -Wextra -Wpedantic -Wconversion -I include \
  src/data/data.cpp src/data/zip_import.cpp tests/test_zip_import.cpp -lz -o /tmp/sky_test_zip_import
/tmp/sky_test_zip_import
```

All fixtures use independently generated test plugin/archive bytes, no original game resources. The host suite checks wrapped whole-install selective import, actual >4 GiB sparse ZIP64 local offsets without allocating >4 GiB of physical data, both descriptor forms, deflate and stored data, native reparse of extracted Skyrim ESM/BSA and classic Oblivion ESM/BSA103, mismatched/mixed game master rejection, explicit RAR4/5/7z/incomplete/split ZIP format errors, duplicate/ambiguous paths, traversal, special members, local/central mismatch, corrupted CRC, unsupported methods/encryption, bounds, cancellation, unchanged prior imports and refusal of nonseekable descriptors. Physical Android/provider behavior and actual user game-file compatibility remain unverified until the user supplies their legal files and tests on device.

Technical references: [PKWARE ZIP Application Note](https://support.pkware.com/pkzip/appnote), [ZIP APPNOTE.TXT](https://pkware.cachefly.net/webdocs/casestudies/APPNOTE.TXT), [zlib manual](https://zlib.net/manual.html). Original bounded reader; zlib is the only compression dependency.
