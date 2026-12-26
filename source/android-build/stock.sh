#!/usr/bin/env bash
# Build the named shader-replacement variant from a clean port tree and our locally compiled engine.
set -euo pipefail
export LC_ALL=C
: "${BUILD_DIR:?Dedicated phase1 workspace}" "${PORT_CHECKOUT:?Pinned port Git checkout}"
B=$(cd "$BUILD_DIR" && pwd -P)
P=$(cd "$PORT_CHECKOUT" && pwd -P)
T=${STOCK_STAGE:-$B/stock-stage}; T=$(realpath -m "$T")
[[ "$T" != "$B/tree" && "$T" != "$P" ]] || { echo 'Do not use the baseline source checkout as stock stage' >&2; exit 64; }
S=$B/tree/source; V=$T/source; PIN=138d8ac496a8c65aba542db92685ce782a64352f
[[ $(git -C "$P" rev-parse HEAD) == "$PIN" ]]
case "${1:-}" in
 prepare)
  : "${STOCK_OVERLAY_DIR:?Path to the render/stock_variant sources from the reviewed integration commit}"
  [[ ! -e "$T" ]] || { echo 'Stock stage must be a NEW directory; existing stage left untouched.' >&2; exit 65; }
  [[ -f "$B/checked-engine/engine-receipt.txt" && -s "$B/checked-engine/libopenmw.so" ]]
  [[ -f "$S/buildscripts/build/arm64/openmw-prefix/src/openmw-stamp/openmw-done" ]]
  cmp "$B/checked-engine/libopenmw.so" "$S/app/src/main/jniLibs/arm64-v8a/libopenmw.so"
  # This is installed by phase1.sh gl-runtime from the patched GL4ES sources.
  cmp "$S/buildscripts/prefix/arm64/lib/libGL.so" "$S/app/src/main/jniLibs/arm64-v8a/libGL.so" || {
    echo 'Staged local GL may be stripped; require local marker and receipt instead.'
  }
  for pair in openmw-052-0001-libopenmw:libopenmw gl4es-0523-libGL:libGL; do
    digest=$(cut -d' ' -f1 "$S/buildscripts/${pair%:*}.sha256")
    printf '%s  %s\n' "$digest" "$S/app/src/main/jniLibs/arm64-v8a/${pair#*:}.so" | sha256sum --check -
  done
  mkdir -p "$T"; git -C "$P" archive "$PIN" source | tar -xf - -C "$T"
  chmod u+x "$V/gradlew"
  if [[ ${STOCK_NORMALIZE_JNI:-0} == 1 ]]; then python3 -B "$(dirname "$0")/normalize-handheld.py" "$V"; fi
  # No copying of APKs, DEX, untracked source tree or the blended external shader.
  install -d "$V/app/src/main/jniLibs/arm64-v8a" "$V/app/src/main/assets"
  for lib in libopenmw libSDL2 libGL libopenal libcollada-dom2.5-dp libc++_shared; do
    install -m 755 "$S/app/src/main/jniLibs/arm64-v8a/$lib.so" "$V/app/src/main/jniLibs/arm64-v8a/"
  done
  cp -r "$S/app/src/main/assets/libopenmw" "$V/app/src/main/assets/libopenmw"
  # Gradle reads the first field of each locally generated engine/GL receipt.
  for f in openmw-052-0001-libopenmw.sha256 gl4es-0523-libGL.sha256; do
    cp "$S/buildscripts/$f" "$V/buildscripts/$f"
  done
  python3 -B "$STOCK_OVERLAY_DIR/apply.py" "$T" --apply
  test -s "$V/app/src/main/assets/android_stock/android_stock_neutral.omwfx"
  sha256sum "$V/app/src/main/assets/android_stock/android_stock_neutral.omwfx"
  test ! -f "$V/app/src/main/assets/android_omwfx/android_optics_051.omwfx"
  echo "$PIN" > "$T/.stock-source"
  ;;
 apk)
  [[ $(cat "$T/.stock-source") == "$PIN" ]]
  : "${ANDROID_HOME:?SDK 35/r26b}" "${JAVA_HOME:?Full JDK with jlink and javac}"
  test -s "$ANDROID_HOME/platforms/android-35/android.jar"; test -x "$JAVA_HOME/bin/jlink"
  export ANDROID_USER_HOME="${ANDROID_USER_HOME:-$B/android-user}"
  name=${STOCK_LABEL:-stock1}
  case "$name" in ''|*[!A-Za-z0-9._-]*) echo 'Invalid result label'; exit 64;; esac
  mkdir -p "$B/results"; out=$B/results/OpenMW-0.52.0-1-${name}-arm64-debug.apk
  [[ ! -e "$out" ]] || { echo "Refusing to overwrite an existing APK: $out" >&2; exit 65; }
  extra=(); [[ ${STOCK_OFFLINE_REPEAT:-0} != 1 ]] || extra=(--offline --no-build-cache)
  (cd "$V"; bash gradlew --no-daemon --console=plain --max-workers=2 -Dorg.gradle.jvmargs=-Xmx1536m "${extra[@]}" :app:assembleMainlineDebug) 2>&1 | tee "$B/${name}-apk.log"
  f=$V/app/build/outputs/apk/mainline/debug/app-mainline-debug.apk; test -s "$f"
  install -m 644 "$f" "$out"
  python3 - "$out" "$V/app/src/main/assets/android_stock/android_stock_neutral.omwfx" <<'PY'
from pathlib import Path
import sys,zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    assert not any(n.lower().endswith('/android_optics_051.omwfx') for n in z.namelist())
    assert z.read('assets/android_stock/android_stock_neutral.omwfx') == Path(sys.argv[2]).read_bytes()
    assert z.read('lib/arm64-v8a/libopenmw.so') == (Path(sys.argv[2]).parents[2]/'jniLibs/arm64-v8a/libopenmw.so').read_bytes()
PY
  sha256sum "$out" | tee "$B/results/${name}-apk.sha256"
  ;;
 *) echo 'Usage: stock.sh {prepare|apk}' >&2; exit 64;;
esac
