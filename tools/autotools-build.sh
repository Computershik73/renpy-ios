#!/bin/bash
# A library with an autoconf configure (libffi, xz), built for one slice by
# its own configure and make, from tools/prepare.mk:
#
#   bash tools/autotools-build.sh NAME SRC ARCH PREFIX [configure options...]
#
# compiled against the slice's oldest SDK (armv7: iOS 5.1, arm64: 7.1),
# installed into PREFIX (build/<arch>: include/ and lib/).
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tools/env.sh"
NAME="$1"
SRC="$2"
ARCH="$3"
PREFIX="$(mkdir -p "$4" && cd "$4" && pwd)"
shift 4
OUT="$ROOT/build/$NAME/$ARCH"

case "$ARCH" in
  armv7) FLAGS="-target armv7-apple-ios5.0 -isysroot $RENPY_IOS_SDK_OLD -mfpu=neon"; HOST=arm-apple-darwin11 ;;
  arm64) FLAGS="-target arm64-apple-ios7.0 -isysroot $RENPY_IOS_SDK_OLD64"; HOST=aarch64-apple-darwin13 ;;
  *) echo "unknown arch $ARCH" >&2; exit 2 ;;
esac

mkdir -p "$OUT"
cd "$OUT"
SIG="$(printf '%s\n' "$@" "$SRC" "$FLAGS")"
if [ ! -f Makefile ] || [ "$(cat configured.txt 2>/dev/null)" != "$SIG" ]; then
  CC="$RENPY_IOS_TC/clang $FLAGS" \
  CCAS="$RENPY_IOS_TC/clang $FLAGS" \
  CFLAGS="-O2 -fPIC" \
  AR="$RENPY_IOS_TC/llvm-ar" RANLIB="$RENPY_IOS_TC/llvm-ranlib" NM="$RENPY_IOS_TC/llvm-nm" \
    "$SRC/configure" --host=$HOST --build=x86_64-pc-linux-gnu --prefix="$PREFIX" \
      --disable-shared --enable-static "$@" > configure.log 2>&1 ||
    { tail -30 configure.log; tail -40 config.log; exit 1; }
  printf '%s' "$SIG" > configured.txt
fi
make -j"$RENPY_IOS_JOBS" > make.log 2>&1 || { grep -E "error" make.log | head -30; tail -30 make.log; exit 1; }
make install > install.log 2>&1 || { tail -20 install.log; exit 1; }
