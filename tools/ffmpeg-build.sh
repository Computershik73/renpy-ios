#!/bin/bash
# FFmpeg for one slice (tools/prepare.mk): FFmpeg 4.3.1 with
# renpy-build's codec list, built by FFmpeg's own configure and make with the
# theos clang, with NEON: armv7 for iOS 5 against the iOS 5.1 SDK, arm64 for
# iOS 7 against the 7.1 SDK.
#
#   bash tools/ffmpeg-build.sh SRC ARCH PREFIX
#
# FFmpeg chooses its sources from the codecs it is given, so its configure
# and Makefiles stay in charge of the list; tools/prepare.mk runs this, whose
# outputs are the five static libraries.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tools/env.sh"
SRC="$1"
ARCH="$2"
PREFIX="$(mkdir -p "$3" && cd "$3" && pwd)"
OUT="$ROOT/build/ffmpeg/$ARCH"
mkdir -p "$OUT"
cd "$OUT"

DEMUXERS="au avi flac m4v matroska mov mp3 mpegps mpegts mpegtsraw mpegvideo ogg wav"
DECODERS="flac mp2 mp3 mp3on4 mpeg1video mpeg2video mpegvideo msmpeg4v1 msmpeg4v2 msmpeg4v3 mpeg4 pcm_dvd
pcm_s16be pcm_s16le pcm_s8 pcm_u16be pcm_u16le pcm_u8 theora vorbis opus vp3 vp8 vp9"
PARSERS="mpegaudio mpegvideo mpeg4video vp3 vp8 vp9 opus vorbis flac"

CC="$RENPY_IOS_TC/clang"
case "$ARCH" in
  armv7) FLAGS="-target armv7-apple-ios5.0 -isysroot $RENPY_IOS_SDK_OLD -mfpu=neon"; CPU="--arch=arm --cpu=cortex-a8" ;;
  arm64) FLAGS="-target arm64-apple-ios7.0 -isysroot $RENPY_IOS_SDK_OLD64"; CPU="--arch=aarch64" ;;
  *) echo "unknown arch $ARCH" >&2; exit 2 ;;
esac

OPTIONS=(
  --prefix="$PREFIX"
  $CPU --target-os=darwin --enable-cross-compile
  --cc="$CC" --ld="$CC" --as="$CC $FLAGS"
  --ar="$RENPY_IOS_TC/llvm-ar" --ranlib="$RENPY_IOS_TC/llvm-ranlib"
  --nm="$RENPY_IOS_TC/llvm-nm" --strip="$RENPY_IOS_TC/strip"
  --extra-cflags="$FLAGS -O2"
  --extra-ldflags="$FLAGS"
  --enable-pic --enable-static --disable-shared --enable-neon
  --disable-programs --disable-doc --disable-all --disable-everything
  --enable-avcodec --enable-avformat --enable-swresample --enable-swscale --enable-avutil
  --disable-videotoolbox --disable-audiotoolbox --disable-securetransport
  --disable-iconv --disable-zlib --disable-bzlib --disable-lzma --disable-sdl2 --disable-xlib
  --enable-protocol=file
)
for d in $DEMUXERS; do OPTIONS+=(--enable-demuxer=$d); done
for d in $DECODERS; do OPTIONS+=(--enable-decoder=$d); done
for d in $PARSERS; do OPTIONS+=(--enable-parser=$d); done

# configure takes minutes: only when its options change.
SIG="$(printf '%s\n' "${OPTIONS[@]}" "$SRC")"
if [ ! -f config.h ] || [ "$(cat configured.txt 2>/dev/null)" != "$SIG" ]; then
  "$SRC/configure" "${OPTIONS[@]}" > configure.log 2>&1 || { tail -30 configure.log; tail -40 ffbuild/config.log; exit 1; }
  printf '%s' "$SIG" > configured.txt
fi

make -j"$RENPY_IOS_JOBS" > make.log 2>&1 || { grep -E "error" make.log | head -30; tail -30 make.log; exit 1; }
make install > install.log 2>&1 || { tail -20 install.log; exit 1; }
