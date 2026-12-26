#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
: "${BUILD_DIR:?Completed local native+stock1 build dir}" "${STOCK_STAGE:?Dedicated clean demo staging dir}"
B=$(cd "$BUILD_DIR" && pwd -P)
S="$STOCK_STAGE/source"
case "${1:-}" in
 prepare)
  # This validates own source-built native outputs/receipts (no extracted release binaries).
  "$HERE/../../android-build/stock.sh" prepare
  python3 -B "$HERE/overlay.py" "$STOCK_STAGE"
  ;;
 data)
  shift; python3 -B "$HERE/pack_data.py" --stage "$STOCK_STAGE" "$@";;
 apk)
  : "${JAVA_HOME:?Full JDK}" "${ANDROID_HOME:?SDK API 35 + r26b}"
  test -s "$S/app/src/main/assets/demo_world/manifest.json"
  f="$B/results/Frostpine-Demo-0.52.0-1-demo1-arm64-debug.apk"
  [[ ! -e "$f" ]] || { echo 'Existing demo APK is preserved.' >&2; exit 65; }
  (cd "$S"; bash gradlew --offline --no-build-cache --no-daemon --console=plain --max-workers=2 -Dorg.gradle.jvmargs=-Xmx1536m :app:assembleMainlineDebug) 2>&1 | tee "$B/demo-apk.log"
  install -m 644 "$S/app/build/outputs/apk/mainline/debug/app-mainline-debug.apk" "$f"
  python3 - "$S" "$f" <<'PY'
from pathlib import Path
import hashlib,json,sys,zipfile
s,apk=map(Path,sys.argv[1:]);src=s/'app/src/main/assets/demo_world'
m=json.loads((src/'manifest.json').read_text())
expected={x['path'] for x in m['files']}|{'manifest.json'}
with zipfile.ZipFile(apk) as z:
    actual=[n.removeprefix('assets/demo_world/') for n in z.namelist() if n.startswith('assets/demo_world/')]
    assert len(actual)==len(set(actual)) and set(actual)==expected
    for name in sorted(expected): assert z.read('assets/demo_world/'+name)==(src/name).read_bytes(), name
    for name in ['libopenmw.so','libSDL2.so','libGL.so','libopenal.so','libcollada-dom2.5-dp.so','libc++_shared.so']:
        assert z.read('lib/arm64-v8a/'+name)==(s/'app/src/main/jniLibs/arm64-v8a'/name).read_bytes(), name
    assert z.testzip() is None
print('Verified full packaged demo data bytes and six source-built native inputs.')
PY
  sha256sum "$f" | tee "$B/results/demo-apk.sha256"
  ;;
 *) echo 'Usage: build_demo.sh {prepare|data [pack_data args]|apk}' >&2; exit 64;;
esac
