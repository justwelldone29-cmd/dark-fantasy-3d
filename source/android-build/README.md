# Android ARM64, stage 1: actual build, not a released binary repack

The Android port is pinned to [0.52.0-1 / 138d8ac496a8c65aba542db92685ce782a64352f](https://github.com/Andiweli/OpenMW-Android/tree/138d8ac496a8c65aba542db92685ce782a64352f); the engine is [openmw-0.52.0 / 6624b6b9355a58d3f6f79a629c9694d904dc1b3c](https://github.com/OpenMW/openmw/tree/6624b6b9355a58d3f6f79a629c9694d904dc1b3c). No Morrowind/Oblivion files, compiled APK or signing key are in this repository. Do not equate static inspection, AArch64 cross-compilation, APK packaging, installation, world/quest compatibility, or 16 KiB page support.

## Clean workspace

Use Linux x86_64, Bash, C/C++ toolchain, JDK 17+ (observed JDK 21), CMake 3.x, Ninja, GNU Make/Patch, Python 3, gettext/envsubst, wget, curl, rsync, pkg-config, Perl, tar, zip/unzip and standard autotools. Tested host tools CMake 3.31.10, Ninja 1.11.1; Android NDK r26b (26.1.10909125); SDK 35; Gradle 8.9; Android Gradle plugin 8.7.2; Kotlin plugin 1.9.24. The JNI smoke compiles with NDK API 21. Use a spacious build volume; do not put commercial data in the build tree. Dependencies are networked; a complete locked source mirror is **not** presently provided upstream.

```bash
git clone --depth=1 --branch 0.52.0-1 https://github.com/Andiweli/OpenMW-Android.git port
export PORT_CHECKOUT="$PWD/port" BUILD_DIR="$PWD/build-dir" JOBS=3
./android-build/phase1.sh prepare
./android-build/phase1.sh ndk
./android-build/phase1.sh smoke
./android-build/phase1.sh native
```

Each step fails on errors. `prepare` uses `git archive` of the exact reviewed commit, not a dirty checkout. It corrects missing execute permissions and updates two HTTP dependency URLs to HTTPS. It also records the verified Gradle 8.9 distribution SHA-256 in gradle-wrapper.properties so a new wrapper download must match the pinned bytes. `ndk` verifies the ZIP checksum before execution, including cached downloads. `native` executes the release ARM64/ThinLTO superbuild, not `tools/build-openmw-052.sh`, which assumes an already-built static dependency prefix. The full superbuild creates the native engine, dependencies and generated resources. On a 9-core, ~9.7 GiB no-swap build machine, default parallel LLD was killed at the final link after 818/818 target objects were compiled. The launcher limits the engine linker to `-Wl,--threads=1,--thinlto-jobs=1` while keeping the original ARM64 release ThinLTO configuration; Make parallelism is a separate setting. If it stops, do not call it successful. Check `BUILD_DIR/native.log`. There are additional upstream baseline gates after native compilation, including content, marker and digest checks; these are not bypassed by this wrapper.

`smoke` actually compiles the port's own `handheld.c`, not a synthetic file. Confirmed equal output at two distinct absolute source/build roots with the same r26b toolchain after mapping source and NDK paths in debug metadata. Unmodified builds produced different GNU build IDs when compiled from different paths. **This result applies to libhandheld.so only**, not the engine or APK. Use a fresh second directory and compare outputs independently.

## Packaging inputs

Point `ANDROID_HOME` to an Android SDK containing `platforms/android-35/android.jar`, native `ndk/26.1.10909125` (a link to the same installed version is fine) and Build-Tools **34.0.0** (as requested by AGP 8.7.2; a 35-only install was insufficient). Do not mark the engine built unless its native ELF actually exists. If supplying the authorized port-specific shader (see below):

```bash
./android-build/phase1.sh engine-receipt
./android-build/phase1.sh gl-runtime
OPTICS_FILE=/path/to/android_optics_051.omwfx ./android-build/phase1.sh shader
./android-build/phase1.sh apk
```

`engine-receipt` validates the completed native superbuild stamp, ABI cache, patched source marker, AArch64 ELF, absence of debug sections, eight port-specific **binary** markers and generated engine resources. It uses the official fast-path stripping recipe atop the fresh unstripped engine to generate the local SHA receipt required by the Gradle gate; never accepts a prebuilt engine or APK. It will refuse to write the receipt if any check fails.

`gl-runtime` reuses the maintainer’s build script with its hardcoded WSL path relocated. It checks both GL4ES patches, rebuilds with ndk-build and verifies the binary markers before generating the local GL4ES receipt; the original Gradle verification remains enabled. The generated receipt attests to the local build, not a byte match to the release. Debug signing keys belong outside source control.

The port's upstream `verifyOpenMwPayload` checks `assets/android_omwfx/android_optics_051.omwfx`. This 21,671-byte text asset is not in this Git tag; `source/.gitignore` excludes `assets`. Its SHA-256 is `9ca31ee7e093e5a07f92c66626f08387b45c03fbd11ab6c77feeaa755f0ca5b6` in the maintainer's release. Do not substitute an unrelated effect. Source-only reproduction of the published distribution is therefore **not yet established**. The build script accepts an authorized text resource of that exact digest, not a release APK or native binaries. It does not redistribute the shader or claim to establish its redistribution license. The shader/package/GL checks must not be disabled to call the package working. Tests and build results here do not imply any TES IV content is playable.

### External control sample and SHA-256

[The Android port maintainer's APK](https://github.com/Andiweli/OpenMW-Android/releases/download/0.52.0-1/OpenMW.0.52-1.apk) is an external comparison only, not the output of the steps above. [GitHub's published SHA-256](https://github.com/Andiweli/OpenMW-Android/releases/expanded_assets/0.52.0-1) and the independently downloaded artifact agreed: `132e5c8a6245db5d036ac8d60050729fb17e7d549d63ed9525993e699bac6773`. The compiled binaries and DEX have not been copied into this source build. The release debugger, device and page-size checks must be reported separately.

`python3 android-build/progress.py "$BUILD_DIR"` reports completed external targets, last completed steps, visible engine object/ELF files, APK outputs and free space. It does not interpret percentages in nested builds (e.g. 100% of Bullet is not 100% of OpenMW) or report installation/compatibility merely because a file exists.

## Archive lock overlay

`prepare` applies `native-inputs.json` to the clean superbuild CMakeLists: 18 downloaded inputs in the actual ARM64 `openmw` dependency graph, with SHA-256 verified before CMake extraction. The unused `bzip2` standalone target is not in this graph or lock; do not extend the claim to it. `python3 android-build/pin-inputs.py --verify-cache DIR` checks an offline cache or fails. The hashes record the official source URLs that the build fetched; a checksum is not a publisher signature. This overlay was checked against all 18 local archives and its CMake graph configured. The in-flight original compilation used upstream's more limited checks; two full APK builds have **not** yet been compared. The three engine-internal CMake FetchContent inputs (OpenMW Recast, SQLite amalgamation, yaml-cpp) already carry SHA-512 in the pinned engine tree; Android/Maven dependencies are a separate layer.

## Repeatability comparison

Save each independently built APK outside generated Gradle directories. To compare two actual builds, run `python3 android-build/compare-apks.py first.apk second.apk --out comparison.json`. Exit 0 means the entire signed APK is byte-identical; 1 means different. The result also lists added, removed and changed uncompressed ZIP members. If members match but full hashes differ, signer blocks, ZIP timestamps/compression/order or headers can still differ; this is **not** a byte-identical build. Keep the provenance and the dedicated throwaway debug key consistent between runs. Re-running only Gradle packaging cannot establish native compiler repeatability, and a published control and a local debug build use different signing identities.

## Optional separate graphics variant: stock1

After the full native build, engine-receipt and gl-runtime have succeeded, use the reviewed `render/stock_variant/` folder from the integration checkout. This independent APK has a distinct application ID and version. It shares the verified local ARM64 engine and engine-owned standard resources, but replaces the maintainer's combined Android optics with an independently licensed neutral pass. It does not import any APK or the external blended shader.

```bash
export BUILD_DIR=/path/to/finished/phase1 PORT_CHECKOUT=/path/to/pinned/port
export STOCK_OVERLAY_DIR=/path/to/integration/render/stock_variant
# Reuse the same Android/JDK environment used for phase1; choose a NEW staging folder:
export STOCK_STAGE="$BUILD_DIR/stock-stage"
./android-build/stock.sh prepare
./android-build/stock.sh apk
```

Preparation fails on a missing native completion stamp, mismatched local engine/GL receipt, or existing stage. The resulting build must pass its own Gradle verification and package checks. This is not the unchanged upstream APK or a test of installation, gameplay or device graphics. Keep the upstream and stock1 receipts separate.

**Observed artifacts:** both local baseline and the separately identified stock1 were built from this port and the source-built engine. The file names, byte counts, SHA-256 values, source receipts and limitations are in `evidence/local-packages.json`; actual selected build lines in `evidence/native-link-attempts.log`. The current stock1 is signed with a development key, not the upstream key. Its distinct app ID permits a separate installation. The Android tools verified signatures, ARM64 payloads, and identity, but no phone/emulator was used. Targeting Android 21+ does not guarantee every Android version, GPU or 16 KiB-page device can run it.

### Verified independent package repeat

Two different clean stock1 staging paths were packaged with the same cross-compiled engine and local debug key (second Gradle pass offline and without build cache). 1,271 of 1,275 ZIP entries matched. Only the small independently compiled `libhandheld.so` and the three corresponding v1 signature/manifest entries differed; see `evidence/stock1-fresh-packaging.json`. This is a working packaging repeat, **not byte-identical** and **not** a second independent full native engine compile. Use `STOCK_LABEL=stock1-repeat`, a new `STOCK_STAGE` and `STOCK_OFFLINE_REPEAT=1` for repeated packaging. Names must be unique; original APK will not be overwritten. For an explicitly separate determinism experiment, `STOCK_NORMALIZE_JNI=1` during stock-stage preparation gives the helper C compiler normalized paths before linking; this option was not used for the delivered first APK.
