#!/usr/bin/env bash
# Explicitly target one authorized test device; never clears user data, reboots or removes an existing app.
set -euo pipefail
if (($# < 4 || $# > 5)); then echo 'Usage: device_smoke.sh /path/to/adb serial approved.apk new-output-dir [reference|stock1|demo1]' >&2; exit 64; fi
adb=$1; serial=$2; apk=$3; out=$4
case ${5:-reference} in
  reference) pkg=com.ast.openmw;;
  stock1) pkg=com.ast.openmw.stock;;
  demo1) pkg=com.ast.openmw.demo;;
  *) echo 'Unrecognized audit profile' >&2; exit 64;;
esac
[[ -x $adb && -f $apk && -n $serial && ! -e $out ]] || exit 64
mkdir -p "$out"; exec > >(tee "$out/smoke.txt") 2>&1
ab=("$adb" -s "$serial")
echo "UTC=$(date -u +%FT%TZ)"; sha256sum "$apk"
[[ $("${ab[@]}" get-state) == device ]] || { echo 'No authorized device at specified serial.'; exit 2; }
for prop in ro.product.manufacturer ro.product.model ro.build.version.sdk ro.product.cpu.abilist; do printf '%s: ' "$prop"; "${ab[@]}" shell getprop "$prop"; done
"${ab[@]}" shell getconf PAGESIZE || true
# Deliberately refuse to replace even a debug install. No uninstall, no -r.
existing=$("${ab[@]}" shell pm list packages "$pkg" | tr -d '\r')
if grep -Fxq "package:$pkg" <<<"$existing"; then echo "Package already installed: not overwriting. Use a clean test profile/device."; exit 3; fi
"${ab[@]}" install "$apk"
installed=$("${ab[@]}" shell pm list packages "$pkg" | tr -d '\r')
grep -Fxq "package:$pkg" <<<"$installed" || { echo 'Unexpected installed package: verify audit profile and APK.'; exit 3; }
start=$("${ab[@]}" shell am start -W -n "$pkg/ui.activity.MainActivity")
printf '%s\n' "$start"
grep -Eq '^Status: ok' <<<"$start" || { echo 'Launcher start did not report ok'; exit 4; }
sleep 5
pid=$("${ab[@]}" shell pidof "$pkg" | tr -d '\r' | awk '{print $1}') || true
# 'pidof' may be missing on some older Android phones. Do not equate missing tooling with a confirmed crash.
if [[ ! $pid =~ ^[0-9]+$ ]]; then echo 'Could not verify a live package PID at +5 s.'; exit 5; fi
"${ab[@]}" logcat -d --pid="$pid" -t 1000 > "$out/launcher-logcat.txt" 2>/dev/null || true
"${ab[@]}" shell dumpsys gfxinfo "$pkg" framestats > "$out/launcher-ui-framestats.txt" || true
echo 'PASS: fresh installation, launcher am start and alive at +5 s. This does not verify a TES world, a save or gameplay FPS.'
