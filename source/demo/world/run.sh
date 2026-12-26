#!/usr/bin/env bash
set -eu -o pipefail
here=$(cd "$(dirname "$0")" && pwd)
engine=$(cd "${1:?pass OpenMW source checkout}" && pwd)
master=${2:-}
pin=6624b6b9355a58d3f6f79a629c9694d904dc1b3c
[[ $(git -C "$engine" rev-parse HEAD) = "$pin" ]] || { echo 'OpenMW pin mismatch' >&2; exit 1; }
git -C "$engine" diff --quiet "$pin" -- components || { echo 'OpenMW component changes detected' >&2; exit 1; }
build=$(mktemp -d); trap 'rm -rf -- "$build"' EXIT
src=(esm3/esmreader esm3/loadtes3 esm3/loadcell esm3/cellref esm3/loadland esm3/loadstat esm3/loadltex esm3/loadregn esm/formid esm/refid esm/esm3exteriorcellrefid esm/indexrefid esm/stringrefid esm/generatedrefid files/conversion debug/debuglog toutf8/toutf8 files/openfile)
args=(); for u in "${src[@]}"; do args+=("$engine/components/$u.cpp"); done
inc=(); [[ -z ${OSG_INCLUDE_DIR:-} ]] || inc+=("-I$OSG_INCLUDE_DIR")
"${CXX:-c++}" -std=c++20 -ffunction-sections -fdata-sections -Wl,--gc-sections -I"$engine" "${inc[@]}" "$here/probe.cpp" "${args[@]}" -pthread -o "$build/probe"
python3 -B "$here/generate.py" --out "$build"
cmp "$build/Frostpine.omwaddon" "$here/Frostpine.omwaddon"
cmp "$build/placements.json" "$here/placements.json"
if [[ -z "$master" ]]; then "$build/probe" "$build/Frostpine.omwaddon"; else "$build/probe" "$build/Frostpine.omwaddon" "$master"; fi
