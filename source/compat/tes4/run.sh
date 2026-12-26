#!/usr/bin/env bash
set -eu -o pipefail
here=$(cd "$(dirname "$0")" && pwd)
engine=$(cd "${1:?pass path to clean OpenMW 0.52.0 git checkout}" && pwd)
pin=6624b6b9355a58d3f6f79a629c9694d904dc1b3c
[[ $(git -C "$engine" rev-parse HEAD) = "$pin" ]] || { echo 'OpenMW pin mismatch' >&2; exit 1; }
git -C "$engine" diff --quiet "$pin" -- components || { echo 'OpenMW component changes detected' >&2; exit 1; }
build=$(mktemp -d); trap 'rm -rf -- "$build"' EXIT
src=(esm4/reader esm4/loadtes4 esm4/loadglob esm4/loadstat esm/formid esm/refid esm/esm3exteriorcellrefid esm/indexrefid esm/stringrefid esm/generatedrefid files/conversion platform/fileposix vfs/manager debug/debuglog toutf8/toutf8 files/openfile files/constrainedfilestreambuf)
args=(); for u in "${src[@]}"; do args+=("$engine/components/$u.cpp"); done
"${CXX:-c++}" -std=c++20 -ffunction-sections -fdata-sections -Wl,--gc-sections -I"$engine" "$here/probe.cpp" "${args[@]}" -lz -pthread -o "$build/probe"
for v in 0.8 1.0; do
  python3 "$here/make_fixture.py" --version "$v" "$build/synthetic-$v.esp"
  "$build/probe" "$build/synthetic-$v.esp" "$v"
done
