# Android ARM64 build and native application boundary (M4.1)

**This is an interoperability test application, not a standalone RPG or an Oblivion/Skyrim launch.**
The APK contains the original C++20 loaders/probe, native Vulkan renderer and a
small Android Java `NativeActivity` wrapper for diagnostics and Storage Access
Framework (SAF). It contains no Bethesda game executables or resources and no
Winlator/Wine/Box64 compatibility layer. M4's main menu defaults to a technical
Oblivion-format TES IV location comprising nine synthetic CELL/LAND records,
imported test NIF placements and an original third-person test mannequin.
The prior format/terrain probes remain separate. Data can be imported from the
user's whole-game ZIP or supported local single-volume RAR for a limited
**real** Oblivion.esm or Skyrim.esm exterior CELL preview. It is not complete
game execution, and the test location is never substituted for failed
original-data import. No original game resources are bundled.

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
# Android-build also calls the pinned libarchive local build recipe (curl,
# tar/xz, make, autotools configure from upstream release; no global install).
./tools/android-setup.sh
./tools/android-build.sh
```

If using an already provisioned Android SDK, set `ANDROID_SDK_ROOT` (or
`ANDROID_HOME`) and `ANDROID_NDK_HOME` to the corresponding SDK/NDK directories.
To reuse the M1–M3.1 SDK and signing key from the existing checkout, set the
`ANDROID_SDK_ROOT` and `SKY_ANDROID_KEYSTORE` environment variables to those
private local files. Never distribute the signing key. The script also
supports `SKY_ANDROID_BUILD_TOOLS`, `SKY_ANDROID_JOBS` (1–16,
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

The version defaults are **0.1.5-m4.1**, version code **6**, package
`org.skycompat.engine`, compatible with the M1/M2/M3/M3.1/M4 installations if the same local
signing key is reused. The native binary is compiled via Android NDK `aarch64-linux-android26-clang++`
and links Android, log, Vulkan, zlib, and platform C libraries; C++ runtime and
libarchive are statically linked. It exports `ANativeActivity_onCreate` (official NDK
`android_native_app_glue.c`) and JNI methods for reset, mode switching, read-only document metadata indexing,
whole-game ZIP/RAR Data extraction, and actual imported CELL preparation/display. The SDK's
`aapt2`, `d8`, `zipalign` and `apksigner` build the real native APK. `extractNativeLibs=false`,
linker `max-page-size`/`common-page-size=16384`, and `zipalign -P 16` address
Android 15+ devices that use 16 KiB pages. Structural alignment is verified;
actual behavior on a 16 KiB physical Android device is still untested.

## Native lifecycle / input

- At launch the Activity presents a Russian-friendly main menu: **Тестовая
  локация TES IV**, **Импортировать ZIP или RAR игры**, **Открыть импортированные данные**,
  M2 terrain survey, M1 format tests, and separate Data folder diagnostics.
  The default technical mode imports the synthetic test-location fixture from
  generated TES IV ESM/BSA103/NIF/DDS records. The test mannequin consists of ten separate
  original NIF parts, posed by the native runtime; it is not a Skyrim actor.
- `APP_CMD_INIT_WINDOW` initializes Vulkan using `ANativeWindow`; resize/config
  events notify renderer; `APP_CMD_TERM_WINDOW` and destruction release
  resources. Lost surface waits for a new native window. Render and lifecycle
  events stay serialized on the NDK app_glue native worker thread. Focus/pause
  controls the drawing loop. `DrawResult::Presented` is the only success
  condition for a rendered native frame; no GPU-independent fallback is claimed.
- In **Test location** mode, left-half drag is an analog movement control;
  large displacement runs, smaller displacement walks. Right-half drag orbits
  the camera around the test mannequin. Movement samples imported LAND
  terrain, follows bounded slope/step/footprint rules, and updates a
  distance-driven gait and follow camera. A reset returns to the validated
  spawn. This is technical locomotion, not Skyrim animation/Havok or gameplay.
  Static terrain and placed geometry stay cached; only the separate dynamic
  avatar mesh is updated. When fingers lift, the loop finishes deceleration
  and camera smoothing, then sleeps.
- M2 terrain survey and real imported CELL mode use left-half pan, right-half
  orbit and two-finger right-half pinch zoom. M1 format probe keeps look/move.
  The real imported preview has **no test mannequin and no gameplay**.
- A separate app-attached non-focusable `PopupWindow` (no overlay or system
  permissions) supplies **МЕНЮ / ОТЧЁТ / СБРОС / ИМПОРТ ZIP**. Native top-band
  quarter zones are also available if an OEM hides that panel. Menu and status
  labels distinguish synthetic test scene from real imported CELL preview.
  Actual successful presentations are counted, but this count is not FPS.
  Native JNI callbacks dispatch Java views to the UI thread; game extraction
  and real CELL preparation use a separate I/O executor. The native looper
  wakes on explicit mode requests and renders only dirty/active frames.
- Native status logs use tag `SkyCompat`. Physical phone test: install the APK,
  choose Test location, drag left to run and right to orbit, reset, choose M2/M1
  modes, rotate/background/return and verify successful Vulkan presentations.
  Then choose the user's local legal ZIP/RAR, check progress/optional cancellation,
  open imported data and inspect the actual index before optionally showing
  a real supported CELL. No complete gameplay or device FPS is claimed.

## M3.1 orientation hotfix

The user's M3 phone screenshot showed the Java landscape UI upright while the
whole Vulkan scene was rotated 90 degrees and stretched. The Activity remains
`sensorLandscape`; the fault is not solved by rotating the Android UI or
changing character models. The renderer handles surface pre-rotation using
Vulkan surface capabilities, matching projection/extent to the logical screen
and the image orientation. See [Android's official Vulkan pre-rotation guide](https://developer.android.com/games/optimize/vulkan-prerotation).

The Java decor layout publishes logical pixel width/height and display rotation
on layout, configuration and focus changes. Native touch coordinates use that
logical viewport rather than the potentially rotated `ANativeWindow` buffer
extent. Configuration/viewport changes clear stale gesture state and request
swapchain recreation; no Activity recreation or change to the user's data is
required. The **ОТЧЁТ** dialog and `SkyCompat` log include Android UI extent,
native buffer extent, rotation, Vulkan logical/image extent, current transform
and pre-transform. This supports diagnosis of OEM-specific behavior while
preserving the existing UI and all M3 modes. No unrelated gameplay changes.

Physical M3.1 validation still requires installation on the affected phone;
open Test location and confirm avatar upright/no aspect stretch, then rotate
the phone 180° in landscape, background/return, and open the Report. Verify
camera/input zones remain aligned with their on-screen halves. Host orientation
math/headless tests are not a physical Android test.

## M4.1 saved-import recovery and preview diagnostics

The user's M4 device screenshot confirmed an upright rendered scene and a
successful real RAR import (57 Data files, 5,591,305,815 bytes, 60 skipped).
The following real-data probe reported an out-of-range FormID; a complete
original-world render was not shown. M4.1 skips/report unsupported individual
FormIDs rather than relabeling or reconstructing them, and keeps previously
committed imports untouched. No re-download or re-extraction is necessary if
the existing app-specific Data directory is still present.

The existing **Открыть импортированные данные** action remains an explicit
real-cell preview. The chosen committed path is synchronously persisted before
the archive success dialog. If that path is missing, the app searches only
its own committed `import-XXXXXX/Data` directories, requiring one recognized
master with TES4 magic; it never consumes staging dirs or deletes any import.
If multiple valid imports are available, the user can choose the desired one.
The separate **Каталог сохранённых файлов (без индексации)** option shows a
bounded top-level file inventory without loading the complete ESM/BSA indexes
or preparing Vulkan geometry. It can recover a committed Data directory even
if the app was closed immediately after archive extraction.

Native preview progress uses actual phase callbacks (catalog, master/cell
index, decoding terrain/resources, validating frame); there is no invented
percentage. The Java progress/status dialog is restored if the Activity
returns to the foreground and result dialogs are deferred until its window is
usable. A low-memory Android check can decline the experimental preview before
starting. Local durable operation-stage breadcrumbs and (API30+) the app's
own historical process-exit reason are available in **ОТЧЁТ**. No automatic
retry, game-data deletion or new ZIP/RAR selection occurs on restart. A
closed/declined preview releases its pending native frame.

Synthetic host recovery test: `android/tests/TestImportCatalog.java` checks
committed directories, skipped staging/invalid/ambiguous/symlink candidates,
metadata counts and no deletion (8/8). Full real-world compatibility is still
limited to the documented importer subset; M4.1 needs user-device retest.

## Whole-game archive import (M4)

**Импортировать ZIP или RAR игры** launches `ACTION_OPEN_DOCUMENT`, with
read access only to the explicitly selected document. A ZIP or supported RAR
can contain the entire PC installation, including an enclosing game folder.
The native archive dispatcher checks format magic, not the filename extension;
ZIP uses the existing bounded ZIP reader and RAR4/RAR5 use statically linked
libarchive. The app searches for an unambiguous supported Data root and
identifies the master family (`Oblivion.esm` classic TES IV or `Skyrim.esm` TES
V). Mixed/ambiguous roots, unsupported, encrypted or split-volume archives
are refused. This identifies file framing, not authenticity or guaranteed
compatibility. It never launches or extracts Windows EXEs/DLLs, and copies
only supported Data files into application-owned storage. Nonregular or
nonseekable providers are refused; choose a truly local archive. No broad
filesystem/network permission and no download of original game resources.

Java opens a temporary read-only `ParcelFileDescriptor`, passes its borrowed
FD through JNI, and closes it after native extraction returns. `import_game_fd`
uses bounded streaming and its own duplicate; `onArchiveProgress` reports
bytes and file counts with throttled UI updates, while cancellation is polled
during extraction. The existing private root remains `files/skyrim_imports`
(app-specific external storage when mounted; otherwise internal files), so
M1–M3.1 app upgrade retains earlier imports. Native import commits a new
unique private Data directory only after all checks; failures/cancel clean only
the current staging data, preserving all prior imports. The saved preference
contains the committed Data path, checked against app-private roots. Original
archive and extracted game files are never sent to any server. Removing the
app's data or uninstalling can delete its extracted copy; retain the original
archive.

**Открыть импортированные данные** takes that previously committed directory
through `run_imported_cell_probe` on the I/O executor. It uses actual file
indexes and attempts one supported exterior CELL from the recognized base
master; no guessed mod load order. Report lists real checks and limitations.
Only if the returned frame passes native geometry validation is a **Показать
ячейку** action offered. The app then switches to the imported static preview
with its own cached geometry revision. When geometry cannot be decoded, the
actual report remains available and no synthetic fixture is substituted.
No imported actor, quests, Oblivion script runtime, Papyrus game runtime or
complete terrain/shader behavior is claimed. Original user game files and
Android document-provider behavior are not tested on device here.

### Native archive dependency

M4 builds official [libarchive 3.8.12](https://www.libarchive.org/) locally
using `tools/build-libarchive.sh android "$ANDROID_NDK_HOME"`. The pinned
`libarchive-3.8.12.tar.xz` SHA-256 is
`eee4c0cd98fd69ca77fa1d8aaca8fc5ecbb93551f3f577ab4fa81cee86faa950`.
The build verifies this checksum, compiles position-independent AArch64 API26
static objects using the NDK, links `libarchive.a` into `libskycompat.so`, and
packages the upstream notices (see `docs/LIBARCHIVE_NOTICES.txt`). CLI tools,
SDKs, generated dependency objects, source download cache, signing key and
Windows/game binaries are not packaged. `libarchive-build-fingerprints.sha256`
records the exact local static archive and downloaded upstream tarball hashes;
`source-fingerprints.sha256` includes the dependency recipe and notice.

## User-owned files (SAF)

The separate menu action **Папка Data** launches the OS `ACTION_OPEN_DOCUMENT_TREE` picker. It requests a
read grant and persists it when the provider permits it. Only the selected
folder's immediate child metadata are queried, with a 4096-entry cap. UI
reports counts for `.esm/.esp/.esl`, `.bsa`, `.nif`, `.dds`, `.pex` and whether
`Oblivion.esm` or `Skyrim.esm` are present by name. This is not content verification or full Data
loading. The app does not request broad filesystem access or network
permissions. A previous retained grant is released when replaced by a newly
selected folder; no external game content is copied, uploaded or bundled by this separate folder metadata action.

M2 wires `SkyActivity.openSelectedTopLevelFile(name)` and its common opener
through JNI to the native format parsers. On explicit folder selection, or the
Diagnostics **Индекс Data** action, the I/O worker opens an exact, uniquely
listed `Oblivion.esm` or `Skyrim.esm` (case-insensitive basename, only one recognized master) and one deterministic BSA
(first exact unambiguous listed archive name). `ContentResolver` opens these
read-only, and Java closes the detached FD after JNI returns. Native
`Plugin::open_fd` / `BsaArchive::open_fd` take a private CLOEXEC duplicate,
use random-access reads without altering the caller's cursor, and destroy the
index/duplicate before JNI returns. No filesystem path is inferred from a
`content://` URI; non-regular/nonseekable provider descriptors are refused.
The Android-specific metadata budget is capped at 96 MiB per format index,
1.5M records, 250k groups, 500k archive entries, 100k archive folders, and
8 MiB per plugin record (additional format parser limits apply). The loader
reports actual record/group and archive-entry counts or a bounded error.
This does **not** resolve complete Data load order, recurse into resources,
import the original world or launch the game. The worker does not send original
file contents or names to logcat. Restoring a persisted grant at app startup
only enumerates metadata until the user expressly requests Index Data.

## Official technical references and notices

- [NDK NativeActivity concepts](https://developer.android.com/ndk/guides/concepts)
  and [ANativeActivity](https://developer.android.com/ndk/reference/struct/a-native-activity).
- [Android SDK repository metadata](https://dl.google.com/android/repository/repository2-1.xml)
  and [NDK downloads](https://developer.android.com/ndk/downloads). Archive IDs
  and SHA-1 checks are recorded in `tools/android-setup.sh`.
- [Android Storage Access Framework](https://developer.android.com/training/data-storage/shared/documents-files)
  and [Intent ACTION_OPEN_DOCUMENT_TREE](https://developer.android.com/reference/android/content/Intent#ACTION_OPEN_DOCUMENT_TREE),
  [ACTION_OPEN_DOCUMENT](https://developer.android.com/reference/android/content/Intent#ACTION_OPEN_DOCUMENT).
- [PopupWindow](https://developer.android.com/reference/android/widget/PopupWindow)
  and [window focus flags](https://developer.android.com/reference/android/view/WindowManager.LayoutParams).
- Technical fixture photo: [Leafy Grass](https://polyhaven.com/a/leafy_grass),
  Charlotte Baglioni via Poly Haven, [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).
  The diffuse image was converted to 512² BC1 DDS and passed through synthetic
  BSA/DDS import. The built APK includes attribution in third-party notices.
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
in build output. M1 installation/triangle rendering was confirmed by the user's physical
phone screenshot. M3 launched on the user’s actual phone but exhibited a 90-degree Vulkan
orientation/aspect fault. M3.1 orientation logic passed host transform and headless Vulkan pixel tests.
M4 launch, orientation and RAR extraction were confirmed by the user's
physical phone screenshots; the subsequent real CELL probe reported a FormID
compatibility error. M4.1 is separately cross-compiled and structurally
verified; the local ADB environment has no connected device. Retesting the
actual real-data preview and all controls on the affected phone is required. No Android FPS or full original-game compatibility is
asserted.
