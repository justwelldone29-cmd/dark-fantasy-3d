#!/usr/bin/env bash
# Host Linux only: explicitly not an Android test. No network downloads.
set -euo pipefail
if (($#!=3)); then echo 'Usage: host_smoke_demo.sh /verified/linux/runtime-dir /original/demo_world output-directory'; exit 64; fi
engine=$(realpath "$1"); bundle=$(realpath "$2"); out=$(realpath -m "$3")
[[ -x $engine/openmw && -f $bundle/settings.cfg && -f $bundle/data/template.omwgame && -f $bundle/data/Frostpine.omwaddon && ! -e $out ]] || exit 64
mkdir -p "$out/home" "$out/config/openmw" "$out/data/openmw" "$out/cache"
cp "$bundle/settings.cfg" "$out/config/openmw/settings.cfg"
cat >> "$out/config/openmw/settings.cfg" <<'EOF'

[Video]
resolution x = 800
resolution y = 600
fullscreen = false
vsync = 0

[Camera]
viewing distance = 4096

[Shadows]
enable shadows = false

[Navigator]
enable = false
EOF
cat > "$out/config/openmw/openmw.cfg" <<EOF
data="$bundle/data"
content=template.omwgame
content=Frostpine.omwaddon
start=Frostpine Village
skip-menu=1
new-game=0
EOF
(cd "$engine"; ./openmw --version) | tee "$out/version.txt"
set +e
(cd "$engine"; env HOME="$out/home" XDG_CONFIG_HOME="$out/config" XDG_DATA_HOME="$out/data" XDG_CACHE_HOME="$out/cache" SDL_VIDEODRIVER=offscreen SDL_AUDIODRIVER=dummy LIBGL_ALWAYS_SOFTWARE=1 LP_NUM_THREADS=2 MESA_SHADER_CACHE_DISABLE=true timeout -k 3s 30s ./openmw --no-sound=1) > "$out/offscreen-smoke.log" 2>&1
rc=$?; echo "$rc" > "$out/exit.txt"
set -e
python3 - "$out/offscreen-smoke.log" "$rc" <<'PY'
import re,sys
text=open(sys.argv[1]).read()
cells={(int(x),int(y)) for x,y in re.findall(r'Loading cell [^\n]+?\((-?\d+),\s*(-?\d+)\)',text)}
expected={(x,y) for x in range(-1,2) for y in range(-1,2)}
result='Loading cell Frostpine Village (0, 0)' in text and expected.issubset(cells) and 'Quitting peacefully.' in text
print('HOST world loading smoke:', 'PASS' if result else 'NOT CONFIRMED')
print('Exit:',sys.argv[2],'; cells:',sorted(cells),'; graphical output not captured.')
raise SystemExit(0 if result else 1)
PY
