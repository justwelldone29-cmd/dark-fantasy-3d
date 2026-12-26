#!/usr/bin/env bash
set -eu -o pipefail
here=$(cd "$(dirname "$0")" && pwd)
engine=$(cd "${1:?pass path to clean OpenMW 0.52.0 git checkout}" && pwd)
pin=6624b6b9355a58d3f6f79a629c9694d904dc1b3c
[[ $(git -C "$engine" rev-parse HEAD) = "$pin" ]] || { echo 'OpenMW pin mismatch' >&2; exit 1; }
git -C "$engine" diff --quiet "$pin" -- components || { echo 'OpenMW component changes detected' >&2; exit 1; }
build=$(mktemp -d); trap 'rm -rf -- "$build"' EXIT
src=(bsa/bsafile bsa/compressedbsafile files/conversion platform/fileposix files/constrainedfilestreambuf)
args=(); for u in "${src[@]}"; do args+=("$engine/components/$u.cpp"); done
inc=(); [[ -z ${LZ4_INCLUDE_DIR:-} ]] || inc+=("-I$LZ4_INCLUDE_DIR")
"${CXX:-c++}" -std=c++20 -ffunction-sections -fdata-sections -Wl,--gc-sections -I"$engine" "${inc[@]}" "$here/probe_bsa.cpp" "${args[@]}" -lz "${LZ4_LIB:--llz4}" -o "$build/probe"
python3 "$here/make_archive.py" "$build"
"$build/probe" "$build/raw.bsa" "$build/reference.dds"
"$build/probe" "$build/zlib.bsa" "$build/reference.dds"
