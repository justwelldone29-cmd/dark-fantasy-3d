#!/usr/bin/env bash
# Receipts for SOURCED local outputs only. Fails before writing on incomplete payload.
set -euo pipefail
: "${BUILD_DIR:?Set BUILD_DIR to the dedicated phase1 workspace}"
b=$(cd "$BUILD_DIR" && pwd -P); s=$b/tree/source; bs=$s/buildscripts; super=$bs/build/arm64; e=$super/openmw-prefix/src/openmw-build
pinned=6624b6b9355a58d3f6f79a629c9694d904dc1b3c
[[ $(cat "$s/.phase1-port") == 138d8ac496a8c65aba542db92685ce782a64352f ]]
for f in "$super/openmw-prefix/src/openmw-stamp/openmw-done" "$e/CMakeCache.txt" "$e/libopenmw.so" "$super/openmw-prefix/src/openmw/components/terrain/material.cpp"; do [[ -f $f ]] || { echo "Missing independent superbuild product: $(basename "$f")" >&2; exit 67; }; done
# Upstream patch-chain final marker and binary-specific proof; never accept an APK or external SO here.
grep -Fq 'OPENMW_ANDROID_052_GLES2_STATE' "$super/openmw-prefix/src/openmw/components/terrain/material.cpp"
grep -Eq '^ANDROID_ABI:[^=]+=arm64-v8a$' "$e/CMakeCache.txt"
ndk=$bs/toolchain/ndk/toolchains/llvm/prebuilt/linux-x86_64/bin
out=$b/checked-engine; mkdir -p "$out"
"$ndk/llvm-strip" --strip-unneeded -o "$out/libopenmw.so" "$e/libopenmw.so"
"$ndk/llvm-readelf" -h "$out/libopenmw.so" > "$out/header.txt"; grep -Fq AArch64 "$out/header.txt"
"$ndk/llvm-readelf" -S "$out/libopenmw.so" > "$out/sections.txt"; ! grep -Eq '\.debug_(info|line|str|abbrev)' "$out/sections.txt" || { echo 'unexpected debug sections' >&2; exit 72; }
for marker in 'OpenMW 0.52.0' OPENMW_ANDROID_SWAP_INTERVAL OPENMW_ANDROID_SUN_RAY OPENMW_BEST_ATTACK OpenMW-Perf OPENMW_ANDROID_REFRESH_HZ OPENMW_UTF8_CONTENT_FILES OPENMW_SYNC_VOICE_SUBTITLES; do grep -aFq "$marker" "$out/libopenmw.so" || { echo "Missing native marker: $marker" >&2; exit 73; }; done
v=$s/app/src/main/assets/libopenmw; test -s "$v/resources/version"; grep -Fq '0.52.0' "$v/resources/version"; grep -Fxq "commit=$pinned" "$v/openmw/openmw-engine-version.txt"
for f in defaults.bin gamecontrollerdb.txt openmw.base.cfg; do test -s "$v/openmw/$f"; done
# Upstream superbuild strips with `llvm-strip`; fast Linux/WSL path uses --strip-unneeded.
# Write only the direct freshly stripped engine produced above, then calculate its local receipt.
jni=$s/app/src/main/jniLibs/arm64-v8a/libopenmw.so; install -m 755 "$out/libopenmw.so" "$jni"
sha256sum "$e/libopenmw.so" "$out/libopenmw.so" > "$out/engine-receipt.txt"; sha256sum "$jni" > "$bs/openmw-052-0001-libopenmw.sha256"
cat "$out/engine-receipt.txt"; echo 'Verified freshly built engine and generated local native receipt; this is not an APK or runtime test.'
