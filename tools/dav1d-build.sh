#!/bin/bash
# dav1d for one slice (tools/prepare.mk): the AV1 decoder libavif uses, by
# its own meson build, with NEON -- armv7 for iOS 5 against the iOS 5.1 SDK,
# arm64 for iOS 7 against the 7.1 SDK.
#
#   bash tools/dav1d-build.sh SRC ARCH PREFIX
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tools/env.sh"
SRC="$1"
ARCH="$2"
PREFIX="$(mkdir -p "$3" && cd "$3" && pwd)"
# On Linux's file system: ninja looks at every file's time.
OUT="$RENPY_IOS_CACHE/dav1d/$ARCH"
mkdir -p "$(dirname "$OUT")"

case "$ARCH" in
  armv7) FLAGS="'-target', 'armv7-apple-ios5.0', '-mfpu=neon', '-isysroot', '$RENPY_IOS_SDK_OLD'"; FAMILY=arm ;;
  arm64) FLAGS="'-target', 'arm64-apple-ios7.0', '-isysroot', '$RENPY_IOS_SDK_OLD64'"; FAMILY=aarch64 ;;
  *) echo "unknown arch $ARCH" >&2; exit 2 ;;
esac

rm -rf "$OUT"
mkdir -p "$OUT"
cat > "$OUT/cross.txt" <<EOF
[binaries]
c = ['$RENPY_IOS_TC/clang', $FLAGS]
ar = '$RENPY_IOS_TC/llvm-ar'
ranlib = '$RENPY_IOS_TC/llvm-ranlib'
strip = '$RENPY_IOS_TC/strip'

[host_machine]
system = 'darwin'
cpu_family = '$FAMILY'
cpu = '$ARCH'
endian = 'little'
EOF

# 8 and 10 bits a channel: AVIF has both.
meson setup "$OUT/build" "$SRC" --cross-file "$OUT/cross.txt" --prefix "$PREFIX" --libdir lib \
  --buildtype release --default-library static -Denable_tools=false -Denable_tests=false \
  -Denable_asm=true -Dlogging=false > "$OUT/setup.log" 2>&1 || { tail -30 "$OUT/setup.log"; exit 1; }
ninja -C "$OUT/build" -j"$RENPY_IOS_JOBS" install > "$OUT/make.log" 2>&1 || { grep -E "error" "$OUT/make.log" | head -30; tail -20 "$OUT/make.log"; exit 1; }
