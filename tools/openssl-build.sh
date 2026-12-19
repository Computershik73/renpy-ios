#!/bin/bash
# OpenSSL for one slice (tools/prepare.mk): OpenSSL 3.3.2, the version
# renpy-build uses, configured as renpy-build configures it for its other
# platforms (Configure cc: no shared libraries, no assembly, no engines, no
# programs), for one slice against its oldest SDK, into PREFIX.
#
#   bash tools/openssl-build.sh SRC ARCH PREFIX
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tools/env.sh"
SRC="$1"
ARCH="$2"
PREFIX="$(mkdir -p "$3" && cd "$3" && pwd)"
OUT="$ROOT/build/openssl/$ARCH"

case "$ARCH" in
  # clang makes calls to libatomic of armv7's 64-bit atomics, which iOS
  # has no library for: OpenSSL's own fallbacks, under a lock, instead.
  armv7) FLAGS="-target armv7-apple-ios5.0 -isysroot $RENPY_IOS_SDK_OLD -mfpu=neon -DBROKEN_CLANG_ATOMICS"; BITS=32 ;;
  arm64) FLAGS="-target arm64-apple-ios7.0 -isysroot $RENPY_IOS_SDK_OLD64"; BITS=64 ;;
  *) echo "unknown arch $ARCH" >&2; exit 2 ;;
esac

mkdir -p "$OUT"
cd "$OUT"
if [ ! -f Makefile ] || [ "$(cat configured.txt 2>/dev/null)" != "$SRC $FLAGS" ]; then
  CC="$RENPY_IOS_TC/clang $FLAGS" AR="$RENPY_IOS_TC/llvm-ar" RANLIB="$RENPY_IOS_TC/llvm-ranlib" \
    perl "$SRC/Configure" cc no-shared no-asm no-engine no-apps no-tests no-docs threads \
      no-async -DOPENSSL_NO_APPLE_CRYPTO_RANDOM \
      --prefix="$PREFIX" --libdir=lib --openssldir=/private/var/mobile/.renpy-openssl \
      > configure.log 2>&1 || { tail -30 configure.log; exit 1; }
  printf '%s' "$SRC $FLAGS" > configured.txt
fi
make -j"$RENPY_IOS_JOBS" build_libs > make.log 2>&1 || { grep -E "error" make.log | head -30; tail -30 make.log; exit 1; }
make install_dev > install.log 2>&1 || { tail -20 install.log; exit 1; }
