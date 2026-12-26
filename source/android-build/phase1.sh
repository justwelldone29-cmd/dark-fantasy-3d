#!/usr/bin/env bash
# OpenMW Android 0.52.0-1 Linux x86_64 builder. No copyrighted game data needed.
set -euo pipefail
export LC_ALL=C
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
PORT=138d8ac496a8c65aba542db92685ce782a64352f
ENGINE=6624b6b9355a58d3f6f79a629c9694d904dc1b3c
NDKSHA=ad73c0370f0b0a87d1671ed2fd5a9ac9acfd1eb5c43a7fbfbd330f85d19dd632
SHADERSHA=9ca31ee7e093e5a07f92c66626f08387b45c03fbd11ab6c77feeaa755f0ca5b6
: "${BUILD_DIR:?Set BUILD_DIR to a dedicated scratch directory}"
mkdir -p "$BUILD_DIR"; B=$(cd "$BUILD_DIR" && pwd -P)
S=$B/tree/source
D=$S/buildscripts
jobs=${JOBS:-3}
case "$jobs" in ''|*[!0-9]*|0) echo 'JOBS must be a positive integer' >&2; exit 64;; esac
sum_eq() { printf '%s  %s\n' "$1" "$2" | sha256sum --check -; }
ensure_source() { test -f "$S/.phase1-port" && grep -Fxq "$PORT" "$S/.phase1-port" || { echo 'Run prepare first in this BUILD_DIR' >&2; exit 65; }; }
case "${1:-help}" in
 prepare)
   : "${PORT_CHECKOUT:?Path to clean Andiweli/OpenMW-Android Git checkout}"
   test "$(git -C "$PORT_CHECKOUT" rev-parse HEAD)" = "$PORT"
   test ! -e "$S" || { echo 'Refusing to overwrite an existing build source tree' >&2; exit 66; }
   mkdir -p "$B/tree"; git -C "$PORT_CHECKOUT" archive "$PORT" source | tar -xf - -C "$B/tree"
   # Published tree stores direct-invocation helper scripts as non-executable 100644.
   find "$D" -type f \( -name '*.sh' -o -name '*.py' -o -name gas-preprocessor.pl \) -exec chmod u+x {} +
   chmod u+x "$S/gradlew"
   wrapper=$S/gradle/wrapper/gradle-wrapper.properties
   grep -Fxq 'distributionUrl=https\://services.gradle.org/distributions/gradle-8.9-bin.zip' "$wrapper"
   ! grep -q '^distributionSha256Sum=' "$wrapper" || { echo 'Unexpected Gradle distribution hash setting' >&2; exit 65; }
   printf '%s\n' 'distributionSha256Sum=d725d707bfabd4dfdc958c624003b3c80accc03f7037b5122c4b1d0ef15cecab' >> "$wrapper"

   # Avoid plaintext source transport; content version is unchanged.
   sed -i 's@URL http://prdownloads.sourceforge.net@URL https://prdownloads.sourceforge.net@; s@URL http://ffmpeg.org@URL https://ffmpeg.org@' "$D/CMakeLists.txt"
   python3 "$HERE/pin-inputs.py" --patch "$D/CMakeLists.txt"
   python3 "$HERE/low-disk-deploy.py" "$D/build.sh"
   # Constrain only LLD for the engine: ThinLTO remains enabled. Native dependency flags
   # stay unchanged. By default LLD enables all host hardware threads, independent of -j.
   python3 - "$D/CMakeLists.txt" <<'PYLNK'
import sys
from pathlib import Path
p=Path(sys.argv[1]); s=p.read_text(); anchor='set(OPENMW_COMMON\n'
if s.count(anchor)!=1: raise SystemExit('unexpected native CMake layout')
p.write_text(s.replace(anchor,anchor+'        "-DCMAKE_SHARED_LINKER_FLAGS=$ENV{LDFLAGS} -Wl,--threads=1,--thinlto-jobs=1"\n'))
PYLNK
   # Headers/libraries and ICU are built by build.sh, not assumed to be installed.
   printf '%s\n' "$PORT" > "$S/.phase1-port"; echo "Prepared $S";;
 ndk)
   ensure_source; mkdir -p "$D/downloads"; dst=$D/downloads/ndk-r26b.zip
   if [[ -n ${NDK_ZIP:-} ]]; then sum_eq "$NDKSHA" "$NDK_ZIP"; cp --reflink=auto "$NDK_ZIP" "$dst";
   elif [[ ! -f $dst ]]; then curl -fL --retry 2 -o "$dst.part" https://dl.google.com/android/repository/android-ndk-r26b-linux.zip; sum_eq "$NDKSHA" "$dst.part"; mv "$dst.part" "$dst"; fi
   sum_eq "$NDKSHA" "$dst"; (cd "$D"; ARCH=arm64 bash include/setup-ndk.sh);;
 smoke)
   ensure_source; ndk=$(realpath "$D/toolchain/ndk"); mkdir -p "$B/smoke"
   SOURCE_DATE_EPOCH=0 "$ndk/ndk-build" -B -j"$jobs" APP_CFLAGS="-ffile-prefix-map=$S=/src -ffile-prefix-map=$ndk=/ndk -fdebug-compilation-dir=/src" NDK_PROJECT_PATH=null APP_BUILD_SCRIPT="$S/app/src/main/cpp/Android.mk" APP_ABI=arm64-v8a APP_PLATFORM=android-21 NDK_OUT="$B/smoke/obj" NDK_LIBS_OUT="$B/smoke/lib"
   f=$B/smoke/lib/arm64-v8a/libhandheld.so; readelf -h "$f" | grep -E 'Class:|Machine:'; readelf -h "$f" | grep -Fq 'AArch64'; sha256sum "$f";;
 native)
   ensure_source; sum_eq "$NDKSHA" "$D/downloads/ndk-r26b.zip"
   for tool in curl wget cmake make ninja patch python3 envsubst rsync cc c++ unzip pkg-config perl; do command -v "$tool" >/dev/null || { echo "Missing host tool: $tool" >&2; exit 69; }; done
   export PATH="$D/toolchain/ndk/toolchains/llvm/prebuilt/linux-x86_64/bin:$PATH"
   (cd "$S"; bash buildscripts/build.sh --arch arm64 --lto --jobs "$jobs") 2>&1 | tee "$B/native.log"
   lib=$S/app/src/main/jniLibs/arm64-v8a/libopenmw.so
   test -s "$lib"; readelf -h "$lib" | grep -Fq 'AArch64'; grep -aFq 'OpenMW 0.52.0' "$lib"
   grep -Fxq "commit=$ENGINE" "$S/app/src/main/assets/libopenmw/openmw/openmw-engine-version.txt"
   echo 'Native produced a runtime. Run the separate APK target and installation tests.';;
 engine-receipt)
   ensure_source; bash "$HERE/stamp-engine.sh";;
 gl-runtime)
   ensure_source
   # Run the maintainer's full GL4ES rebuild checks; replace only the workstation-specific root.
   python3 - "$S" <<'PYGL'
from pathlib import Path
import sys
p=Path(sys.argv[1])/'tools'/'build-gl4es-0523.sh'; t=p.read_text(); key='BS="/mnt/e/Development/Android/OpenMW/openmw-android/buildscripts"'; assert t.count(key)==1, 'unexpected upstream GL4ES layout'
p.with_name('build-gl4es-phase1.sh').write_text(t.replace(key,'BS="$PROJECT/buildscripts"'))
PYGL
   bash "$S/tools/build-gl4es-phase1.sh" "$jobs" 2>&1 | tee "$B/gl-runtime.log";;
 shader)
   # Accept only explicitly supplied asset source; do not extract DEX, .so or proprietary data.
   ensure_source; : "${OPTICS_FILE:?Provide the exact port-authored android_optics_051.omwfx source you may use}"
   sum_eq "$SHADERSHA" "$OPTICS_FILE"; install -m 0644 -D "$OPTICS_FILE" "$S/app/src/main/assets/android_omwfx/android_optics_051.omwfx";;
 apk)
   ensure_source; : "${ANDROID_HOME:?Point at an SDK with API 35, build-tools, and NDK 26.1.10909125}"
   test -s "$ANDROID_HOME/platforms/android-35/android.jar"; test -s "$ANDROID_HOME/ndk/26.1.10909125/source.properties"
   for f in libopenmw libSDL2 libGL libopenal libcollada-dom2.5-dp libc++_shared; do test -s "$S/app/src/main/jniLibs/arm64-v8a/$f.so" || { echo "Missing native product: $f.so"; exit 70; }; done
   sum_eq "$SHADERSHA" "$S/app/src/main/assets/android_omwfx/android_optics_051.omwfx"
   for j in javac jlink; do [[ -x ${JAVA_HOME:-/nonexistent}/bin/$j ]] || command -v "$j" >/dev/null || { echo "Missing full JDK tool $j" >&2; exit 69; }; done
   export ANDROID_USER_HOME="${ANDROID_USER_HOME:-$B/android-user}"
   mkdir -p "$ANDROID_USER_HOME"; chmod u+rwx,go-rwx "$ANDROID_USER_HOME"
   # Keep verifyOpenMwPayload enabled. A stale digest must not be changed merely to pass.
   (cd "$S"; bash gradlew --no-daemon --console=plain --max-workers=2 -Dorg.gradle.jvmargs=-Xmx1536m :app:assembleMainlineDebug) 2>&1 | tee "$B/apk.log";;
 *) echo 'Usage: phase1.sh {prepare|ndk|smoke|native|engine-receipt|gl-runtime|shader|apk}'; exit 64;;
esac
