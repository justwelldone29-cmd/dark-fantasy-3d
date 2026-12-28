# Native Skyrim data compatibility engine (technical preview)
A clean-room native Android ARM64/C++20/Vulkan engine project whose purpose is to load a user's own legally obtained original Skyrim game data. **Not a standalone RPG or a working Skyrim port yet.** No Bethesda files, executable, proprietary game assets, quests, cities, characters or custom playable worlds are included. No Windows emulation.

## Host diagnostics
```sh
make -j2 test
build/host/skyprobe --self-test build/host/synthetic
build/host/skyprobe --data /path/to/your/legally-owned/Skyrim/Data
```
The second mode is read-only and currently indexes supported data formats; it does not start Skyrim.

## Android
See `docs/android.md` and `tools/android-build.sh`. The app is a technical test of native code, import diagnostics and Vulkan presentation, not a game. Test on a real arm64-v8a Vulkan-capable device before relying on compatibility or performance.

See [architecture](docs/ARCHITECTURE.md), [compatibility contract](docs/PROJECT_CONTRACT.md), and module reports. The intended scope is original game data interoperability; the missing real Data directory remains an integration blocker.
