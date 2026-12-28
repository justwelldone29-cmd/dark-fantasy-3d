#!/usr/bin/env bash
# No Gradle/Windows/emulation layer: build Android ARM64 C++20 with NDK clang;
# compile the small Java SAF/lifecycle shell; zip-align and debug-sign APK.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SDK=${ANDROID_SDK_ROOT:-${ANDROID_HOME:-"$ROOT/tools/android-sdk-local"}}
NDK=${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-"$SDK/ndk/27.3.13750724"}}
if [[ ! -d $NDK && -d "$SDK/ndk/android-ndk-r27d" ]]; then NDK="$SDK/ndk/android-ndk-r27d"; fi
BUILD_TOOLS=${SKY_ANDROID_BUILD_TOOLS:-"$SDK/build-tools/35.0.0"}
if [[ ! -x "$BUILD_TOOLS/aapt2" && -x "$SDK/build-tools/android-15/aapt2" ]]; then BUILD_TOOLS="$SDK/build-tools/android-15"; fi
ANDROID_JAR="$SDK/platforms/android-35/android.jar"
HOST_TAG=${SKY_NDK_HOST_TAG:-linux-x86_64}
TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/$HOST_TAG/bin"
CC="$TOOLCHAIN/aarch64-linux-android26-clang"
CXX="$TOOLCHAIN/aarch64-linux-android26-clang++"
GLUE="$NDK/sources/android/native_app_glue"
BUILD=${SKY_ANDROID_BUILD_DIR:-"$ROOT/android/.build"}
VERSION_CODE=${SKY_VERSION_CODE:-6}
VERSION_NAME=${SKY_VERSION_NAME:-0.1.5-m4.1}
if [[ ! $VERSION_NAME =~ ^[A-Za-z0-9._-]+$ || ! $VERSION_CODE =~ ^[1-9][0-9]*$ ]]; then
  echo 'Invalid version code/name' >&2; exit 1
fi
for tool in "$CC" "$CXX" "$TOOLCHAIN/llvm-strip" "$TOOLCHAIN/llvm-readelf" "$BUILD_TOOLS/aapt2" "$BUILD_TOOLS/d8" "$BUILD_TOOLS/zipalign" "$BUILD_TOOLS/apksigner"; do
  [[ -x $tool ]] || { echo "Missing Android tool: $tool. Run tools/android-setup.sh or set ANDROID_HOME/ANDROID_NDK_HOME." >&2; exit 1; }
done
[[ -f $ANDROID_JAR && -f "$GLUE/android_native_app_glue.c" ]] || { echo 'Missing SDK API35/NDK native_app_glue'; exit 1; }
for command in java keytool zip sha256sum python3; do command -v "$command" >/dev/null || { echo "Missing host utility: $command" >&2; exit 1; }; done
# Enforce pinned versions unless consuming an explicitly supplied compatible SDK.
printf 'NDK: '; grep '^Pkg.Revision' "$NDK/source.properties" || true
printf 'SDK build tools: '; grep '^Pkg.Revision' "$BUILD_TOOLS/source.properties" || true
mkdir -p "$BUILD/output" "$BUILD/keys"
BUILD=$(cd "$BUILD" && pwd)
# Pinned libarchive source is fetched/hash-verified by this local ARM64 recipe.
# We statically link only the library, never the CLI tools or host cache.
"$ROOT/tools/build-libarchive.sh" android "$NDK"
LIBARCHIVE_DIR="$ROOT/build/libarchive-android"
LIBARCHIVE_STATIC="$LIBARCHIVE_DIR/lib/libarchive.a"
[[ -f "$LIBARCHIVE_STATIC" && -f "$LIBARCHIVE_DIR/include/archive.h" && -f "$ROOT/docs/LIBARCHIVE_NOTICES.txt" ]] || { echo 'Missing ARM64 libarchive build/license' >&2; exit 1; }
(cd "$ROOT" && sha256sum build/libarchive-android/lib/libarchive.a tools/third-party-cache/libarchive-3.8.12.tar.xz) > "$BUILD/output/libarchive-build-fingerprints.sha256"
WORK=$(mktemp -d "$BUILD/work.XXXXXXXX")
echo "Work directory: $WORK"
# Keep all build products on failure for diagnostics; remove temporary object files after successful build.
cleanup() { rc=$?; if [[ $rc == 0 ]]; then rm -rf -- "$WORK"; else echo "Build failed; kept $WORK" >&2; fi; }
trap cleanup EXIT
mkdir -p "$WORK/obj" "$WORK/classes" "$WORK/dex" "$WORK/stage/lib/arm64-v8a" "$WORK/stage/assets"
# Hash the actual checked-out source and headers before build; verify again before delivery.
(cd "$ROOT" && { find src include android/app/src/main -type f -print0; printf '%s\0' tools/android-build.sh tools/android-setup.sh tools/build-libarchive.sh docs/LIBARCHIVE_NOTICES.txt; } | sort -z | xargs -0 sha256sum) > "$WORK/source-fingerprints.sha256"
# Redistribute notices for the NDK app glue and statically linked runtime, not the SDK/NDK tooling itself.
for notice in "$GLUE/NOTICE" "$NDK/NOTICE.toolchain" "$NDK/toolchains/llvm/prebuilt/$HOST_TAG/sysroot/NOTICE"; do
  [[ -f $notice ]] || { echo "Missing NDK license notice: $notice" >&2; exit 1; }
  printf '\n--- Android NDK component notices ---\n' >> "$WORK/stage/assets/THIRD_PARTY_NOTICES.txt"
  cat "$notice" >> "$WORK/stage/assets/THIRD_PARTY_NOTICES.txt"
done
cat >> "$WORK/stage/assets/THIRD_PARTY_NOTICES.txt" <<'NOTICE'

--- M2 technical terrain fixture photo texture ---
Leafy Grass by Charlotte Baglioni via Poly Haven (CC0 1.0 Universal).
https://polyhaven.com/a/leafy_grass
https://creativecommons.org/publicdomain/zero/1.0/
Diffuse photograph converted to 512x512 BC1 DDS in the synthetic BSA fixture.
No Bethesda, Oblivion or Skyrim textures are included.
NOTICE
printf '\n--- Native libarchive (ZIP/RAR archive support) notices ---\n' >> "$WORK/stage/assets/THIRD_PARTY_NOTICES.txt"
cat "$ROOT/docs/LIBARCHIVE_NOTICES.txt" >> "$WORK/stage/assets/THIRD_PARTY_NOTICES.txt"

# C++ sources are shared with the host probes, plus the Android-only Vulkan backend.
shopt -s nullglob
sources=("$ROOT"/src/data/*.cpp "$ROOT"/src/assets/*.cpp "$ROOT"/src/world/*.cpp "$ROOT"/src/runtime/*.cpp 
         "$ROOT"/src/render/render_core.cpp "$ROOT"/src/render/vulkan_android.cpp
         "$ROOT"/src/library.cpp "$ROOT"/src/import.cpp "$ROOT"/src/probe.cpp "$ROOT"/src/android/*.cpp)
(( ${#sources[@]} >= 10 )) || { echo 'Engine source modules incomplete' >&2; exit 1; }
for src in "${sources[@]}"; do [[ -f $src ]] || { echo "Missing engine source: $src" >&2; exit 1; }; done
objects=()
"$CC" -O2 -fPIC -ffunction-sections -fdata-sections -I"$GLUE" -c "$GLUE/android_native_app_glue.c" -o "$WORK/obj/native_app_glue.o"
objects+=("$WORK/obj/native_app_glue.o")
# Compile in bounded batches (same flags for each object) to avoid exhausting the runner.
JOBS=${SKY_ANDROID_JOBS:-4}
[[ $JOBS =~ ^[1-9][0-9]*$ ]] && (( JOBS <= 16 )) || { echo 'SKY_ANDROID_JOBS must be 1..16'; exit 1; }
pids=()
wait_batch() {
  local pid failed=0
  for pid in "${pids[@]}"; do wait "$pid" || failed=1; done
  pids=()
  [[ $failed == 0 ]] || { echo 'Native compilation failed' >&2; exit 1; }
}
for src in "${sources[@]}"; do
  relative=${src#"$ROOT"/}
  obj="$WORK/obj/${relative//\//__}.o"
  objects+=("$obj")
  echo "CXX $relative"
  "$CXX" -std=c++20 -O2 -fPIC -ffunction-sections -fdata-sections -D_FILE_OFFSET_BITS=64 \
      -Wall -Wextra -Wno-missing-field-initializers -ffile-prefix-map="$ROOT=/skycompat" \
      -I"$ROOT/include" -I"$GLUE" -I"$LIBARCHIVE_DIR/include" -c "$src" -o "$obj" &
  pids+=("$!")
  if (( ${#pids[@]} >= JOBS )); then wait_batch; fi
done
wait_batch
LIB="$WORK/stage/lib/arm64-v8a/libskycompat.so"
"$CXX" -shared -static-libstdc++ -Wl,--no-undefined -Wl,--gc-sections -Wl,-z,max-page-size=16384 \
    -Wl,-z,common-page-size=16384 -Wl,-soname,libskycompat.so "${objects[@]}" \
    "$LIBARCHIVE_STATIC" -landroid -llog -lvulkan -lz -o "$LIB"
"$TOOLCHAIN/llvm-strip" --strip-unneeded "$LIB"
"$TOOLCHAIN/llvm-readelf" -h -lW -d -Ws "$LIB" > "$BUILD/output/native-elf.txt"
# Validate the actual binary, not just the compiler target argument.
python3 - "$LIB" <<'PY'
import struct,sys
p=sys.argv[1]
with open(p,'rb') as f:
    head=f.read(64)
    assert head[:4]==b'\x7fELF' and head[4:6]==b'\x02\x01', 'Expected little-endian ELF64'
    assert struct.unpack_from('<H',head,18)[0]==183, 'Expected EM_AARCH64'
    phoff=struct.unpack_from('<Q',head,32)[0]
    entsize,num=struct.unpack_from('<HH',head,54)
    assert entsize >= 56 and 0 < num <= 1024, 'Invalid ELF program headers'
    f.seek(phoff)
    loads=[]
    for _ in range(num):
        ph=f.read(entsize)
        typ,flags,off,vaddr,paddr,fsz,msz,align=struct.unpack_from('<IIQQQQQQ',ph)
        if typ == 1:
            loads.append(align)
            assert align >= 16384 and off % 16384 == vaddr % 16384, 'PT_LOAD not 16 KiB compatible'
    assert loads, 'ELF has no loadable segments'
print('ELF ABI: ARM64; PT_LOAD alignment:', ', '.join(hex(v) for v in loads))
PY
grep -q 'ANativeActivity_onCreate' "$BUILD/output/native-elf.txt"
grep -q 'Java_org_skycompat_engine_SkyActivity_nativeResetCamera' "$BUILD/output/native-elf.txt"
grep -q "Java_org_skycompat_engine_SkyActivity_nativeSetUiViewport" "$BUILD/output/native-elf.txt"
grep -q "Java_org_skycompat_engine_SkyActivity_nativeSelectMode" "$BUILD/output/native-elf.txt"
grep -q "Java_org_skycompat_engine_SkyActivity_nativeImportGameArchive" "$BUILD/output/native-elf.txt"
grep -q "Java_org_skycompat_engine_SkyActivity_nativePrepareImportedData" "$BUILD/output/native-elf.txt"
grep -q "Java_org_skycompat_engine_SkyActivity_nativeShowImportedData" "$BUILD/output/native-elf.txt"
grep -q "Java_org_skycompat_engine_SkyActivity_nativeDiscardPreparedData" "$BUILD/output/native-elf.txt"
grep -q "Java_org_skycompat_engine_SkyActivity_nativeIndexDocument" "$BUILD/output/native-elf.txt"
if grep -Eq 'NEEDED.*(libc\+\+_shared|libarchive)\.so' "$BUILD/output/native-elf.txt"; then echo 'Unexpected shared libc++ or libarchive dependency' >&2; exit 1; fi

# NativeActivity subclass implements status/SAF selection only; Java does not render.
JAVA_SRC=("$ROOT"/android/app/src/main/java/org/skycompat/engine/*.java)
if command -v javac >/dev/null; then
  JAVAC=(javac)
else
  JAVAC=(java -m jdk.compiler/com.sun.tools.javac.Main)
fi
if command -v jar >/dev/null; then
  JAR=(jar)
else
  JAR=(java -m jdk.jartool/sun.tools.jar.Main)
fi
"${JAVAC[@]}" -encoding UTF-8 -Xlint:-options -source 8 -target 8 -bootclasspath "$ANDROID_JAR" -d "$WORK/classes" "${JAVA_SRC[@]}"
"${JAR[@]}" cf "$WORK/classes.jar" -C "$WORK/classes" .
"$BUILD_TOOLS/d8" --min-api 26 --lib "$ANDROID_JAR" --output "$WORK/dex" "$WORK/classes.jar"
cp "$WORK/dex/classes.dex" "$WORK/stage/classes.dex"
"$BUILD_TOOLS/aapt2" link -I "$ANDROID_JAR" --manifest "$ROOT/android/app/src/main/AndroidManifest.xml" \
    --min-sdk-version 26 --target-sdk-version 35 --version-code "$VERSION_CODE" --version-name "$VERSION_NAME" \
    -o "$WORK/unsigned.apk"
(cd "$WORK/stage" && zip -q -X -0 "$WORK/unsigned.apk" classes.dex lib/arm64-v8a/libskycompat.so && zip -q -X -9 "$WORK/unsigned.apk" assets/THIRD_PARTY_NOTICES.txt)
"$BUILD_TOOLS/zipalign" -P 16 -f 4 "$WORK/unsigned.apk" "$WORK/aligned.apk"

# Local debug signing only; no secret production key in source/GitHub. A stable
# local key is reused for subsequent builds in the same workspace.
KEYSTORE=${SKY_ANDROID_KEYSTORE:-"$BUILD/keys/skycompat-debug.jks"}
ALIAS=${SKY_ANDROID_KEY_ALIAS:-skycompatdebug}
STOREPASS=${SKY_ANDROID_STOREPASS:-android}
KEYPASS=${SKY_ANDROID_KEYPASS:-android}
export STOREPASS KEYPASS
if [[ ! -f $KEYSTORE ]]; then
    if [[ -n ${SKY_ANDROID_KEYSTORE:-} ]]; then echo "Specified keystore not found" >&2; exit 1; fi
    keytool -genkeypair -noprompt -storetype JKS -keystore "$KEYSTORE" -storepass:env STOREPASS \
       -keypass:env KEYPASS -alias "$ALIAS" -keyalg RSA -keysize 2048 -validity 3650 -dname 'CN=Sky Compatibility Debug,O=Local Technical Build,C=US'
fi
APK="$BUILD/output/SkyCompat-${VERSION_NAME}-arm64-debug.apk"
"$BUILD_TOOLS/apksigner" sign --ks "$KEYSTORE" --ks-key-alias "$ALIAS" --ks-pass env:STOREPASS \
    --key-pass env:KEYPASS --v1-signing-enabled true --v2-signing-enabled true --v3-signing-enabled true --v4-signing-enabled false \
    --out "$APK.tmp" "$WORK/aligned.apk"
"$BUILD_TOOLS/apksigner" verify --verbose --print-certs "$APK.tmp" > "$BUILD/output/apk-signature.txt"
"$BUILD_TOOLS/zipalign" -c -P 16 -v 4 "$APK.tmp" > "$BUILD/output/apk-alignment.txt"
"$BUILD_TOOLS/aapt2" dump badging "$APK.tmp" > "$BUILD/output/apk-manifest.txt"
"$BUILD_TOOLS/aapt2" dump xmltree --file AndroidManifest.xml "$APK.tmp" > "$BUILD/output/apk-xmltree.txt"
python3 - "$APK.tmp" <<'PY'
import sys,zipfile,struct
with zipfile.ZipFile(sys.argv[1]) as z:
    assert z.testzip() is None, 'Invalid APK CRC'
    names=z.namelist()
    libs=[n for n in names if n.startswith('lib/') and n.endswith('.so')]
    assert libs==['lib/arm64-v8a/libskycompat.so'], f'Unexpected packaged ABI/libraries: {libs}'
    assert 'classes.dex' in names and 'AndroidManifest.xml' in names
    assert z.getinfo(libs[0]).compress_type==zipfile.ZIP_STORED
    assert not any(n.lower().endswith(('.esm','.esp','.esl','.bsa','.nif','.dds','.pex','.ess')) for n in names), 'Game resources must not be in APK'
    i=z.getinfo(libs[0]);f=z.fp;f.seek(i.header_offset);h=f.read(30)
    nl,xl=struct.unpack_from('<HH',h,26);data_offset=i.header_offset+30+nl+xl
    assert data_offset%16384==0, f'Native .so ZIP entry offset: {data_offset}'
    print('APK ZIP: CRC verified, ARM64-only library, DEX present, no game resources; native data offset',data_offset)
PY
# Fail rather than report success for a build made from changing sources.
(cd "$ROOT" && sha256sum -c --status "$WORK/source-fingerprints.sha256") || { echo 'Source changed during build; repeat on frozen sources.' >&2; exit 1; }
(cd "$ROOT" && sha256sum -c --status "$BUILD/output/libarchive-build-fingerprints.sha256") || { echo 'Libarchive build changed during APK compilation' >&2; exit 1; }
cp "$WORK/source-fingerprints.sha256" "$BUILD/output/source-fingerprints.sha256"
mv -f "$APK.tmp" "$APK"
(cd "$BUILD/output" && sha256sum "$(basename "$APK")" > "$(basename "$APK").sha256")
printf 'APK: %s\n' "$APK"
cat "$BUILD/output/$(basename "$APK").sha256"
