# Local RAR/RAR5 game Data import (M4)

This component accepts an explicitly user-selected, legally obtained, seekable
local archive descriptor. There is no downloader, DRM handling, installer,
Windows execution, external decompressor, archive password handling, or
network access during import. It supports ordinary ZIP by dispatching to the
existing ZIP/ZIP64 implementation, and standalone RAR/RAR5 by integrating the
native open-source libarchive decoder. A Data archive is not the game itself:
only the currently supported ESM/ESP/BSA/NIF/DDS components can inspect/render
selected original files, and Skyrim/Oblivion gameplay is not claimed.

## Build and license

Pinned libarchive **3.8.12**, official HTTPS release tar.xz:
https://www.libarchive.org/downloads/libarchive-3.8.12.tar.xz
SHA-256 `eee4c0cd98fd69ca77fa1d8aaca8fc5ecbb93551f3f577ab4fa81cee86faa950`
(verified against the GitHub release API asset digest:
https://api.github.com/repos/libarchive/libarchive/releases/tags/v3.8.12).
The unmodified source is compiled to independent static host and ARM64/API26
libraries with zlib; no shared libarchive dependency and no global install.
`tools/build-libarchive.sh` uses the official upstream configure build, and
for Android includes upstream `contrib/android/include/android_lf.h`. The
build disables unrelated optional library/tool dependencies. The project's
RAR path registers only unfiltered RAR or RAR5 input, chosen by exact magic;
it does not auto-enable programs or unrelated archive formats.

- `tools/build-libarchive.sh host` -> `build/libarchive-host/lib/libarchive.a`,
  public headers in `build/libarchive-host/include` (also built by Makefile).
- `tools/build-libarchive.sh android /absolute/path/to/android-ndk-r27d` ->
  `build/libarchive-android/lib/libarchive.a`, corresponding include directory.
  Link the static archive after C++ objects and before `-lz`.
- License: upstream BSD-style distribution with exceptions documented in
  `COPYING`; source-file-specific copyright notices are retained in
  `docs/LIBARCHIVE_NOTICES.txt` and installed APK third-party notices.
  Build/download cache `tools/third-party-cache` is excluded from release
  source exports; the pinned script retrieves it reproducibly. No SDK, NDK,
  or runtime executable tools are repackaged in the APK.

## Import contract and limits

`sky::archiveimport::import_game_fd(fd,root,limits,progress,cancel)` in
`include/sky/archive_import.hpp` returns the established ZIP Result and game
family detection. `fd` is borrowed. Duplicated file-descriptor ownership
and bounded `pread` callbacks prevent movement of the caller's offset;
file identity, size and timestamps are rechecked prior to commit. Use only a
private trusted destination directory.

- Exact RAR magic, independent bounded framing audit of raw headers/ranges,
  header checksums, explicit end marker and no trailing data; reject
  volume, per-member split and encryption indications. No SFX, adjacent
  volumes, encrypted archives, links, special files, sparse files or absolute
  paths. Reject traversal, duplicate normalized ASCII-case-folded paths,
  parent-file conflicts, overlong name/component/path depth and bad metadata.
- With the raw size/CRC inventory as independent evidence, the first
  libarchive pass lists metadata and rejects duplicate/ambiguous masters; exactly
  one `skyrim.esm` or `oblivion.esm` basename determines the containing Data
  root. Limits cap archive bytes, number of members, metadata, per-member
  unpacked size and cumulative **all member** unpacked size (including
  skipped members, to bound solid-history work). Missing/unsupported members
  or decoder errors fail explicitly. Progress/cancellation are checked on
  scans, block reads/skips and data writes; a decoder call already in progress
  is not forcibly interrupted.
- Second pass on the same descriptor verifies member inventory again and
  streams allowed data members to newly created private files. Top-level
  ESM/ESP/ESL/BSA and allowlisted loose resource extensions only; native EXE,
  DLL, loaders, installers and unexpected files skipped, never executed.
  Actual output length must match declared size. Selected output bytes are
  independently CRC32-checked against raw headers when a CRC is present
  (RAR4 normally carries one; RAR5 can omit it). This addresses stored RAR
  EOF paths in the upstream decoder that may not validate file CRC. RAR5
  entries without CRC are still subject to full decoder/error/length checks;
  no independent checksum is claimed for a missing CRC. Skipped payloads
  are not copied or independently checksummed. No arbitrary permissions,
  links, or archive paths are applied to the filesystem. Existing imports
  are not overwritten. New files are exclusively created, fsynced, and the
  completed `Data/` directory renamed to a unique committed import. Failed
  or cancelled attempts clean only their own temporary directory.
- Before commit, selected master is indexed by the bounded native TES4
  parser and the classic Oblivion/Skyrim-family record framing must match
  its filename. This is format verification, not ownership or authenticity
  verification, nor a complete game compatibility guarantee.

## Reproduction

`make build/host/test_archive_import && build/host/test_archive_import`
uses entirely invented stored RAR4/RAR5 files and synthetic ESM/BSA/loose
asset bytes, including malformed inputs. Result: **16/16** grouped archive
tests passed, covering both families, nested Data root, precise selected
file bytes, BSA103 verification, executable skipping, caller-offset
preservation, traversal/duplicates/mixed master, links and specials,
volumes/splits, independent header and selected payload CRC mismatch,
truncation, path/count/metadata/unpacked limits, incorrect master framing,
and cancellation/staging cleanup. Additionally, actual compressed blocks
from libarchive's own official, licensed test distribution were inserted
into entirely synthetic Oblivion archive containers with valid ESM/BSA103:
RAR4 `test_read_format_rar_compress_normal.rar.uu` 7,091 compressed bytes
decoded to 20,111 bytes (matching file CRC and expected test length/tail);
RAR5 `test_read_format_rar5_compressed.rar.uu` 361 bytes decoded to the exact
1,200-byte mathematical test sequence. No original game or downloaded
third-party game archive is tested or shipped. Unusual/solid archive variants
may not decode with the supported libarchive implementation and are not
claimed generally compatible. Explicit end records are required, so some
older unusual valid archives are intentionally not accepted. The ARM64 build
uses the same C++ importer and pinned native decoder. Physical phone storage-
provider and RAR extraction performance still require a real device test.

Primary references: https://www.libarchive.org/ ,
https://github.com/libarchive/libarchive/tree/v3.8.12 ,
https://www.rarlab.com/technote.htm .
