#!/usr/bin/env bash
# Installs pinned official Google Android SDK/NDK archives into this workspace only.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SDK=${SKY_LOCAL_ANDROID_SDK:-"$ROOT/tools/android-sdk-local"}
if [[ $(uname -s) != Linux || $(uname -m) != x86_64 ]]; then
  echo "This pinned archive installer targets Linux x86_64. Use an existing SDK/NDK on other hosts." >&2
  exit 1
fi
mkdir -p "$SDK/downloads" "$SDK/ndk" "$SDK/build-tools" "$SDK/platforms"
fetch() {
  local local_name=$1 url=$2 sha1=$3 file="$SDK/downloads/$1"
  if [[ -f $file ]] && printf '%s  %s\n' "$sha1" "$file" | sha1sum -c --status -; then
    printf 'Verified cached archive: %s\n' "$local_name"
    return
  fi
  local temporary
  temporary=$(mktemp "$SDK/downloads/.download.XXXXXX")
  curl -fL --retry 2 --connect-timeout 20 -o "$temporary" "https://dl.google.com/android/repository/$url"
  if ! printf '%s  %s\n' "$sha1" "$temporary" | sha1sum -c -; then
    rm -f "$temporary"
    echo "Archive SHA-1 does not match Google's repository metadata: $url" >&2
    exit 1
  fi
  mv -f "$temporary" "$file"
}
# Pinned identifiers and SHA-1 values from official repository2-1.xml.
fetch ndk-r27d.zip android-ndk-r27d-linux.zip 22105e410cf29afcf163760cc95522b9fb981121
fetch build-tools35.zip build-tools_r35_linux.zip 2cfaa0bbb2336e9ec18ed3ecea84fa2e2af607bc
fetch platform35.zip platform-35_r02.zip 0bb560a90a7a2cbd0dd8348224d518b638fe7949
if [[ ! -x "$SDK/ndk/android-ndk-r27d/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android26-clang++" ]]; then
  unzip -q -o "$SDK/downloads/ndk-r27d.zip" -d "$SDK/ndk"
fi
if [[ ! -x "$SDK/build-tools/35.0.0/aapt2" && ! -x "$SDK/build-tools/android-15/aapt2" ]]; then
  unzip -q -o "$SDK/downloads/build-tools35.zip" -d "$SDK/build-tools"
fi
if [[ ! -f "$SDK/platforms/android-35/android.jar" ]]; then
  unzip -q -o "$SDK/downloads/platform35.zip" -d "$SDK/platforms"
fi
if [[ ${1:-} == --with-adb ]]; then
  fetch platform-tools.zip platform-tools_r37.0.4-linux.zip ea47cb02c83c6194957d618fe62c3d68bccd7f38
  if [[ ! -x "$SDK/platform-tools/adb" ]]; then
    unzip -q -o "$SDK/downloads/platform-tools.zip" -d "$SDK"
  fi
fi
printf 'Workspace Android SDK/NDK ready: %s\n' "$SDK"
