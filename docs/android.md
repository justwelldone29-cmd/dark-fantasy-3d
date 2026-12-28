# Android ARM64 build and native application boundary (M1)

**This is an interoperability test application, not a standalone RPG or a Skyrim launch.**
The APK contains the original C++20 loaders/probe, native Vulkan renderer and a
small Android Java `NativeActivity` wrapper for diagnostics and Storage Access
Framework (SAF). It contains no Bethesda game executables or resources and no
Winlator/Wine/Box64 compatibility layer. The only rendered resource is the
synthetic technical mesh produced by the integrated native probe. Nothing is
substituted when the imported technical geometry is missing or rejected.

## Build (Linux x86_64 host)

Pinned official Android packages: NDK **r27d / 27.3.13750724**, SDK Build Tools
**35.0.0**, SDK Platform **Android 35 revision 2**. The NDK targets Android API
26 (Android 8), `arm64-v8a` only, and the manifest targets API 35. Native Vulkan
is requested at runtime; devices without Vulkan don't get falsely reported as
rendering successfully. No Gradle is required.

```sh
cd skyrim-native
# Needs curl, unzip, sha1sum, a host Java JDK (or modular Java with jdk.compiler
# and jdk.jartool), keytool, zip, python3, sha256sum. The installer writes only
# under tools/android-sdk-local; verifies archived SHA-1 against Google's metadata.
./tools/android-setup.sh
./tools/android-build.sh
```

If using an already provisioned Android SDK, set `ANDROID_SDK_ROOT` (or
`ANDROID_HOME`) and `ANDROID_NDK_HOME` to the corresponding SDK/NDK directories.
The script also supports `SKY_ANDROID_BUILD_TOOLS`, `SKY_ANDROID_JOBS` (1–16,
default 4), `SKY_ANDROID_BUILD_DIR`, `SKY_VERSION_CODE`, and `SKY_VERSION_NAME`.
The default output location is `android/.build/output/`; the SDK, compiler
objects and debug signing key are excluded from source-control by local ignore
rules. Output includes APK, SHA-256, native ELF, signature, manifest and
zipalign reports, and a source fingerprint manifest checked before/after build.
The recipe is pinned/repeatable, not a promise of byte-identical APKs across
hosts: the debug certificate and ZIP/signing timestamps can differ.

A local RSA debug key is generated in `android/.build/keys/` and reused if it
remains present. The APK is **debug-signed**, suitable only for testing; keep
that key private and keep using the same key for upgrades, or Android will
reject installing over the prior package. No production key is generated or
published. For a CI runner, use the same commands and a securely supplied
`SKY_ANDROID_KEYSTORE`, `SKY_ANDROID_KEY_ALIAS`, `SKY_ANDROID_STOREPASS` and
`SKY_ANDROID_KEYPASS` if signing with a separate authorized key. A newly generated
CI debug key does not update an installation signed by the local key.

The native binary is compiled via Android NDK `aarch64-linux-android26-clang++`
and links Android, log, Vulkan, zlib, and platform C libraries; C++ runtime is
statically linked. It exports `ANativeActivity_onCreate` (official NDK
`android_native_app_glue.c`) and the JVM JNI method for reset. The SDK's
`aapt2`, `d8`, `zipalign` and `apksigner` build the real native APK. `extractNativeLibs=false`,
linker `max-page-size`/`common-page-size=16384`, and `zipalign -P 16` address
Android 15+ devices that use 16 KiB pages. Structural alignment is verified;
actual behavior on a 16 KiB physical Android device is still untested.

## Native lifecycle / input

- `android_main` runs `sky::probe::run_technical_probe` in the app's private
  data directory. It uses only generated synthetic fixtures, then validates and
  supplies `Report.frame` to `sky::render::Renderer`.
- `APP_CMD_INIT_WINDOW` initializes Vulkan using `ANativeWindow`; resize/config
  events notify renderer; `APP_CMD_TERM_WINDOW` and destruction release
  resources. Lost surface waits for a new native window. Render and lifecycle
  events stay serialized on the NDK app_glue native worker thread. Focus/pause
  controls the drawing loop. `DrawResult::Presented` is the only success
  condition for a rendered native frame; no GPU-independent fallback is claimed.
- Right-half drag rotates technical camera; left-half drag moves it. Reset
  returns to the probe camera; these controls are **camera diagnostics only**,
  not gameplay. A small optional Java status overlay and native top-band tap
  fallback offer **PROBE / RESET VIEW / SELECT DATA**. Native UI callbacks use
  JNI, attach to JavaVM as required and dispatch Java views to the UI thread.
  OEM-specific overlay behavior/touch is not verified on a device.
- Native status logs use tag `SkyCompat`. Example phone test (after sideloading
  with explicit user consent): `adb logcat -s SkyCompat`, open diagnostics,
  verify actual Vulkan `Presented`, move camera, rotate/background/return and
  confirm no repeated Vulkan failures.

## User-owned files (SAF)

`SELECT DATA` launches the OS `ACTION_OPEN_DOCUMENT_TREE` picker. It requests a
read grant and persists it when the provider permits it. Only the selected
folder's immediate child metadata are queried, with a 4096-entry cap. UI
reports counts for `.esm/.esp/.esl`, `.bsa`, `.nif`, `.dds`, `.pex` and whether
`Skyrim.esm` is present by name. This is not content verification or full Data
loading. The app does not request broad filesystem access or network
permissions. A previous retained grant is released when replaced by a newly
selected folder; no external game content is copied, uploaded or bundled.

`SkyActivity.openSelectedTopLevelFile(name)` implements a future read-only
FD boundary. It accepts only an exact uniquely listed name (not arbitrary
paths), opens the corresponding document through `ContentResolver` and
transfers ownership by `detachFd()`. The C++ consumer must close it. There is
**not yet an Android native parser consuming that interface**. Current native
loaders and `probe_directory` use local filesystem paths; SAF `content://`
URIs cannot simply be treated as filesystem paths. Next step: a bounded
seekable data-source adapter with correct handling of non-seekable provider
FDs, archive random access and nested resources, then integration against user
provided legal Data. SAF provider access, UI, and lifecycle need actual
Android device verification.

## Official technical references and notices

- [NDK NativeActivity concepts](https://developer.android.com/ndk/guides/concepts)
  and [ANativeActivity](https://developer.android.com/ndk/reference/struct/a-native-activity).
- [Android SDK repository metadata](https://dl.google.com/android/repository/repository2-1.xml)
  and [NDK downloads](https://developer.android.com/ndk/downloads). Archive IDs
  and SHA-1 checks are recorded in `tools/android-setup.sh`.
- [Android Storage Access Framework](https://developer.android.com/training/data-storage/shared/documents-files)
  and [Intent ACTION_OPEN_DOCUMENT_TREE](https://developer.android.com/reference/android/content/Intent#ACTION_OPEN_DOCUMENT_TREE).
- [Android 16 KiB pages](https://developer.android.com/guide/practices/page-sizes),
  [APK signing verification](https://developer.android.com/tools/apksigner).
- Android NDK `native_app_glue` is AOSP Copyright 2010 and Apache License 2.0.
  The official NDK app_glue/sysroot/toolchain notices are included in
  `assets/THIRD_PARTY_NOTICES.txt` in the built APK; LLVM/libc++ sources carry
  their own license terms (Apache-2.0 with LLVM exception among others). The
  proprietary SDK tool archives/NDK installers are downloaded from Google and
  must not be added to source releases. `libvulkan.so`, `libz.so` and other
  platform libraries are loaded from Android, not bundled as proprietary assets.

## Verification scope

Host build has compiled the entire native codebase with Android NDK ARM64 API26
and packaged/validly debug-signed the native APK. The build script checks ELF
architecture and PT_LOAD alignments, exported native entry points, absence of
`libc++_shared.so` dependency, APK ZIP CRC and uncompressed 16 KiB `.so` entry,
ARM64-only ABI, DEX and absence of bundled `.esm/.esp/.esl/.bsa/.nif/.dds/.pex/.ess`
game files. Android SDK manifest, signature and alignment reports are provided
in build output. Physical device and emulator rendering/installation have not
been tested (ADB returned no connected devices); no Android FPS or full
original-game compatibility is asserted.
