# Frostpine: isolated Android standalone demo

This is **not** Oblivion's commercial data or a compatibility claim. It is an independently named OpenMW 0.52.0 ARM64 test application using the already source-built stock1 runtime. The launcher installs the verified bundled public-domain template + original Frostpine map and art into its own app storage; no Morrowind.ini, external game-folder permission, Bethesda archive or legacy data migration. It starts a fresh game in Frostpine Village by OpenMW's supported start, skip-menu, new-game options. Native mobile graphics and mouse/touch handling are unchanged. The separate app ID does not overwrite Stock1.

## Reproduce staging

Use a successfully compiled native+stock1 stage, full JDK and Android SDK configured as documented in android-build/. Set the standard BUILD_DIR, PORT_CHECKOUT, STOCK_OVERLAY_DIR, JAVA_HOME, ANDROID_HOME, GRADLE_USER_HOME and ANDROID_USER_HOME. Choose a **new** STOCK_STAGE directory, and use the exact, hydrated template and generated map/art discussed in the separate agents' source manifests. No published native APK binary is used.

```bash
./demo/launcher/build_demo.sh prepare
./demo/launcher/build_demo.sh data \
 --template-data /verified/template/data \
 --template-manifest /verified/template/template-manifest.json \
 --settings /verified/template/settings.cfg \
 --template-license /verified/template/LICENSE \
 --template-authors /verified/template/AUTHORS.md \
 --world /original/Frostpine.omwaddon \
 --world-license /original/LICENSE.md \
 --world-source 'Original Frostpine world generator, commit 21d94d54f22d1629319eda49a19115f4afbffe6f' \
 --art-data /verified/fantasy/data \
 --art-license /verified/fantasy/data/FANTASY_ASSETS.txt \
 --art-source 'Original Frostpine geometry and Poly Haven CC0 materials; see FANTASY_ASSETS.json and .txt'
./demo/launcher/build_demo.sh apk
```

The stock native/graphics verification remains active; the second Gradle gate checks demo manifest, exact file set, SHA-256, license inventory, master/addon order and absence of unexpected commercial-style archives. The packer rejects Git LFS pointers. The installer validates hashes again before creating a configuration. Required template settings are merged with existing **demo app** settings; no other app's data or settings are read. The separate stock1 APK and its manifests are immutable.

## Scope of verification

- Kotlin source compiles on the original project's real Gradle target. Missing demo content is rejected by the dedicated asset gate.
- APK building and static integrity are not equivalent to running on Android. Native compatibility (e.g. 16 KiB devices), GPU support, actual navigation/rendering and performance require a device test.
- Original standalone TES III records are not TES IV Oblivion world/quest compatibility.

The actual current demo APK package was built successfully and read-back verified. Digest, size, manifest and exact build evidence are in evidence/. The local debug signature isn't a store release signature. The original Stock1 and the new demo remain separate Android apps.
