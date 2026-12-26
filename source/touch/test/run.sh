#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail
if (( $# < 1 || $# > 2 )); then
  echo 'usage: run.sh /path/to/Andiweli/OpenMW-Android [--baseline]' >&2; exit 2
fi
root="$(cd "$1" && pwd)"
variant="${2:---patched}"
case "$variant" in --patched|--baseline) ;; *) echo "unknown option: $variant" >&2; exit 2;; esac
this="$(cd "$(dirname "$0")" && pwd)"
pin=138d8ac496a8c65aba542db92685ce782a64352f
rel=source/app/src/main/java/ui/controls
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp/$rel"
for name in Joystick.kt JoystickLeft.kt GamepadEmulator.kt; do
  git -C "$root" show "$pin:$rel/$name" > "$tmp/$rel/$name"
done
if [[ $variant == --patched ]]; then
  git init -q "$tmp"  # isolate git-apply even if TMPDIR is inside another repository
  (cd "$tmp" && git apply --check "$this/../patches/0001-reset-joystick-on-cancel.patch" && git apply "$this/../patches/0001-reset-joystick-on-cancel.patch")
fi
srcfile=source/app/src/main/java/file
mkdir -p "$tmp/$srcfile"
git -C "$root" show "$pin:$srcfile/GameDataValidator.kt" > "$tmp/$srcfile/GameDataValidator.kt"
# GameInstaller is Android-only; use its actual data-layout constants, not mock values.
{
  echo 'package file'
  echo 'object GameInstaller {'
  git -C "$root" show "$pin:$srcfile/GameInstaller.kt" | grep -E '^ *const val (INI_NAME|DATA_NAME) = "[^"]+"$'
  echo '}'
} > "$tmp/$srcfile/GameInstaller.kt"
compiler="${KOTLINC:-kotlinc}"
"$compiler" -version
# Standard CLI bundles its stdlib. Embeddable/compiler-only installations may instead
# set KOTLIN_STDLIB to the matching kotlin-stdlib-1.9.24.jar.
runtime=(-include-runtime)
cp="$tmp/lifecycle.jar"
if [[ -n ${KOTLIN_STDLIB:-} ]]; then
  runtime=()
  cp="$cp:$KOTLIN_STDLIB"
fi
"$compiler" -nowarn "$tmp/$rel"/*.kt "$tmp/$srcfile"/*.kt "$this"/stubs/*.kt "$this/JoystickLifecycle.kt" "$this/DataProbe.kt" "${runtime[@]}" -d "$tmp/lifecycle.jar"
java -cp "$cp" DataProbeKt "$tmp/fixtures"
java -cp "$cp" JoystickLifecycleKt
