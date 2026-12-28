# Native Skyrim data compatibility engine
## Architecture
- Android arm64-v8a NativeActivity, C++20, Vulkan API (requires hardware support checked at runtime). No Winlator, Wine, Box64 or Windows.
- Read-only user-provided data adapter. BSA and plugin framing, indexed archive entries. Path bounds and integer size checks are mandatory.
- Asset decoding: NIF versions differ between classic Skyrim (2011) and Special Edition (2016). Import supported geometry into a common Y-up frame; DDS metadata/decode and future Vulkan texture upload. Unknown records, blocks and shaders reported rather than silently pretending.
- WRLD/CELL/LAND/REFR indexing and streaming boundaries. No new world or RPG gameplay.
- Papyrus PEX parser/decode and deliberately constrained VM. Native functions, engine object bindings, event dispatch, inventory/AI/quests and ESS save compatibility are major future interoperability work; do not claim a working game.
- Native Vulkan presentation, swapchain lifetime, touch input, legal Data picker. No Windows game executable required or used.
- Technical probe composes real parser checks from original synthetic minimal binary fixtures and renders only a decoded technical mesh.

## Reference material
- [Android NDK Vulkan getting started](https://developer.android.com/ndk/guides/graphics/getting-started), [Native APIs](https://developer.android.com/ndk/guides/stable_apis), API level >= 24 and runtime GPU capability checks.
- [Khronos Vulkan specification](https://registry.khronos.org/vulkan/).
- [NifTools NIF XML specification](https://github.com/niftools/nifxml), version-sensitive layouts; no implementation code copied.
- [Microsoft DDS guide](https://learn.microsoft.com/en-us/windows/win32/direct3ddds/dx-graphics-dds-pguide).
- [OpenMW upstream](https://github.com/OpenMW/openmw): open Morrowind engine. Some ESM4/BSA code can inform future compatible work under its licenses, but OpenMW's supported product is Morrowind, not Skyrim. No OpenMW or Bethesda code copied into this first implementation.
- Format-specific public sources and limitations are documented in each component's notes.

## Integration gates
1. Host tests against synthetic data, malformed input, memory bounds, actual parser/decode.
2. ARM64 APK with Vulkan lifecycle and native self-test. A signed build is not proof of installation or Vulkan function on iQOO.
3. User supplies legally obtained original Data files; identify game edition and plugin/asset versions. Do not fetch files elsewhere.
4. Integration tests for real cell/mesh streaming, complete load order/ESL semantics, shader/material/texture uploads, animations/physics and Papyrus native bindings.
5. Quest and save compatibility, Skyrim core mechanics and performance testing on actual devices; not a promise of full compatibility or timeframe.

## M3 runtime/data flow
- Android system ZIP document picker -> read-only descriptor -> streaming C++ ZIP import -> unique app-private Data tree. Windows code is not loaded. Extraction and parsing are separate; report failure and preserve prior imports.
- Imported-data mode -> DataLibrary -> unique Skyrim.esm index -> candidate exterior LAND -> actual static NIF references / supported diffuse DDS -> Vulkan preview; no guessed mod load order or replacement demo content. Missing assets or unsupported records are not fabricated.
- Technical test location -> generated ESM/BSA/NIF/DDS -> same CELL importer -> one cached static Vulkan scene; third-person movement samples actual decoded LAND, and independently updates a ten-part technical avatar. This is numeric gait and heightfield testing, not Havok or Skyrim character animation.

## M4 legacy branch
- Classic TES4 20-byte ESM/GRUP framing distinguished from 24-byte Skyrim-family framing; load order cannot mix these generations. BSA103 read and zlib extraction, sequential NIF 20.0.0.5 stream 11 with known block layouts (unknown block types fail safely). Actual LTEX ICON path resolution and per-quadrant BTXT base textures on LAND; overlays, full texture material fidelity and real game data still unverified.
- RAR4/5 decode uses native pinned libarchive, not a Windows tool. Private bounded two-pass extraction selects one recognized master and allowlisted Data paths, never EXE/DLL. ZIP/ZIP64 remains native selective streaming. Archive recognition does not verify game authenticity/licensing.
- Classic SCPT inspection and TES4SAVEGAME headers are diagnostics only, no quest/script VM or save restoration. No gameplay compatibility claim.
