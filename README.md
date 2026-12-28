# Native Skyrim data compatibility engine (technical preview)
A clean-room native Android ARM64/C++20/Vulkan engine project whose purpose is to load a user's own legally obtained original Skyrim game data. **Not a standalone RPG or a working Skyrim port yet.** No Bethesda files, executable, proprietary game assets, quests, cities, characters or custom playable worlds are included. No Windows emulation.

## M3 third-person and whole-game ZIP import (technical preview)
Native Vulkan test location built from synthetic ESM/BSA/NIF/DDS records, with a ten-part articulated technical avatar and terrain-following movement. The main menu selects a ZIP of the user's licensed full Skyrim installation. The importer finds `Data/Skyrim.esm` (also supports an archive containing Data directly), extracts supported data files privately, and ignores Windows executables. The limited imported-data preview attempts one supported exterior LAND cell from Skyrim.esm; DLC/mod load order, scripts, gameplay, original animations, LAND material layers and full physics are not implemented. Do not distribute original game files.

## M2 technical terrain
Nine synthetic TES5 CELL/LAND records (3×3 connected cells) are decoded by the real data pipeline, with actual CC0 photoscan BC1 DDS sampled through Vulkan. It is not a recreated Skyrim location or a playable RPG. See [terrain fixture and credits](docs/technical-terrain.md).

## Host diagnostics
```sh
make -j2 test
build/host/skyprobe --self-test build/host/synthetic
build/host/skyprobe --terrain-test build/host/synthetic-terrain
build/host/skyprobe --location-test build/host/synthetic-location
build/host/skyprobe --zip-import /path/to/your/licensed/game.zip /path/to/private/imports
python3 tools/test_full_game_zip.py
build/host/skyprobe --data /path/to/your/legally-owned/Skyrim/Data
```
The Data diagnostic is read-only and indexes supported data formats; the ZIP mode performs a bounded private extraction and limited cell preview, not a game launch.

## Android
See `docs/android.md` and `tools/android-build.sh`. The app is a technical test of native code, import diagnostics and Vulkan presentation, not a game. M3 adds a main menu, test third-person scene, whole-game ZIP picker, imported preview and format diagnostics. The original game world remains unvalidated. Test on a real arm64-v8a Vulkan-capable device before relying on compatibility or performance.

See [architecture](docs/ARCHITECTURE.md), [compatibility contract](docs/PROJECT_CONTRACT.md), and module reports. The intended scope is original game data interoperability; the missing real Data directory remains an integration blocker.
