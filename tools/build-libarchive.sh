#!/usr/bin/env bash
# Pinned official libarchive source; only builds locally, no SDK or system install.
# Usage: tools/build-libarchive.sh host|android [absolute_android_ndk]
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
MODE=${1:-host}
VER=3.8.12
DIGEST=eee4c0cd98fd69ca77fa1d8aaca8fc5ecbb93551f3f577ab4fa81cee86faa950
CACHE="$ROOT/tools/third-party-cache"
TARBALL="$CACHE/libarchive-$VER.tar.xz"
SOURCE="$CACHE/source/libarchive-$VER"
OUT="$ROOT/build/libarchive-$MODE"
mkdir -p "$CACHE/source" "$OUT"
if [[ ! -f $TARBALL ]]; then
  curl -fL --retry 2 --connect-timeout 15 --max-time 180 \
    "https://www.libarchive.org/downloads/libarchive-$VER.tar.xz" -o "$TARBALL.tmp"
  printf '%s  %s\n' "$DIGEST" "$TARBALL.tmp" | sha256sum -c - >&2
  mv "$TARBALL.tmp" "$TARBALL"
fi
printf '%s  %s\n' "$DIGEST" "$TARBALL" | sha256sum -c - >&2
if [[ ! -f $SOURCE/configure ]]; then tar -xf "$TARBALL" -C "$CACHE/source"; fi
CONFIG=(--disable-shared --enable-static --disable-bsdtar --disable-bsdcpio --disable-bsdcat --disable-bsdunzip
        --disable-acl --disable-xattr --disable-dependency-tracking --without-bz2lib --without-libb2
        --without-iconv --without-lz4 --without-zstd --without-lzma --without-cng --without-openssl
        --without-md --without-xml2 --without-xmllite --without-bsdxml --without-expat)
case "$MODE" in
 host) CC=${CC:-cc}; AR=${AR:-ar}; RANLIB=${RANLIB:-ranlib}; HOST_ARGS=(); CPPFLAGS='' ;;
 android)
  NDK=${2:-${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-"$ROOT/tools/android-sdk-local/ndk/android-ndk-r27d"}}}
  BIN="$NDK/toolchains/llvm/prebuilt/${SKY_NDK_HOST_TAG:-linux-x86_64}/bin"
  CC="$BIN/aarch64-linux-android26-clang"; AR="$BIN/llvm-ar"; RANLIB="$BIN/llvm-ranlib"
  [[ -x $CC && -x $AR && -x $RANLIB ]] || { echo "Missing NDK r27d toolchain: $BIN" >&2; exit 1; }
  HOST_ARGS=(--host=aarch64-linux-android)
  CPPFLAGS="-I$SOURCE/contrib/android/include"
  ;;
 *) echo 'Usage: tools/build-libarchive.sh host|android [absolute_android_ndk]' >&2; exit 2;;
esac
# Always build with PIC for native shared-library linking; no unrelated filter
# programs invoked by our importer. zlib is system NDK/host dependency.
cd "$OUT"
if [[ ! -f Makefile ]]; then
  CC="$CC" AR="$AR" RANLIB="$RANLIB" CPPFLAGS="$CPPFLAGS" CFLAGS='-O2 -fPIC -ffunction-sections -fdata-sections -D_FILE_OFFSET_BITS=64' \
      "$SOURCE/configure" "${HOST_ARGS[@]}" "${CONFIG[@]}" > configure.log 2>&1 || { tail -n 80 configure.log >&2; exit 1; }
fi
JOBS=${SKY_LIBARCHIVE_JOBS:-4}
[[ $JOBS =~ ^[1-9][0-9]*$ ]] && (( JOBS <= 16 )) || { echo 'SKY_LIBARCHIVE_JOBS must be 1..16' >&2; exit 1; }
make -j"$JOBS" CPPFLAGS="$CPPFLAGS" libarchive.la > build.log 2>&1 || { tail -n 80 build.log >&2; exit 1; }
mkdir -p "$OUT/include" "$OUT/lib"
cp "$SOURCE/libarchive/archive.h" "$SOURCE/libarchive/archive_entry.h" "$OUT/include/"
cp "$OUT/.libs/libarchive.a" "$OUT/lib/libarchive.a"
echo "libarchive $VER ($MODE): $OUT/lib/libarchive.a" >&2
