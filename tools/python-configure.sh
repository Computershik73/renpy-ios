#!/bin/bash
# CPython's configure (tools/prepare.mk),
# run for one slice against its oldest SDK -- armv7 against iOS 5.1, arm64
# against iOS 7.1 -- so that pyconfig.h says what the oldest iOS of that cpu
# has.
#
#   bash tools/python-configure.sh SRC ARCH OUT [GEN]
#
# SRC is the patched copy of Python 3.12 (tools/sources.py), OUT gets pyconfig.h. GEN, when
# given, gets what the host Python generates, the same for every slice: the
# built-in modules' table (config.c), the frozen modules and their
# deep-frozen code. Nothing else of configure's output is used: Theos compiles
# the interpreter from the source list in theos/libpython3_12.mk.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tools/env.sh"
SRC="$1"
ARCH="$2"
OUT="$(mkdir -p "$3" && cd "$3" && pwd)"
GEN="${4:+$(mkdir -p "$4" && cd "$4" && pwd)}"
WORK="$ROOT/build/python-configure/$ARCH"

case "$ARCH" in
  armv7) TARGET="armv7-apple-ios5.0 -mfpu=neon"; SYSROOT="$RENPY_IOS_SDK_OLD"; HOST=armv7-apple-darwin11 ;;
  arm64) TARGET="arm64-apple-ios7.0"; SYSROOT="$RENPY_IOS_SDK_OLD64"; HOST=aarch64-apple-darwin13 ;;
  *) echo "unknown arch $ARCH" >&2; exit 2 ;;
esac

rm -rf "$WORK"
mkdir -p "$WORK" "$OUT"
cd "$WORK"

# What a cross build cannot find out by running a program, and what iOS has
# in its headers but must not be used: getentropy, clock_settime, dup3 and
# pipe2 are newer than iOS 5 and 7, and an app has no terminals.
cat > config.site <<'EOF'
ac_cv_file__dev_ptmx=no
ac_cv_file__dev_ptc=no
ac_cv_little_endian_double=yes
ac_cv_have_long_long_format=yes
ac_cv_func_getentropy=no
ac_cv_func_clock_settime=no
ac_cv_func_dup3=no
ac_cv_func_pipe2=no
ac_cv_func_system=no
ac_cv_buggy_getaddrinfo=no
EOF

CC="$RENPY_IOS_TC/clang -target $TARGET -isysroot $SYSROOT" \
CPP="$RENPY_IOS_TC/clang -E -target $TARGET -isysroot $SYSROOT" \
AR="$RENPY_IOS_TC/llvm-ar" \
READELF=true \
CONFIG_SITE="$WORK/config.site" \
  "$SRC/configure" \
    --host=$HOST \
    --build=x86_64-pc-linux-gnu \
    --with-build-python="$RENPY_IOS_HOSTPY" \
    --disable-shared \
    --disable-test-modules \
    --without-ensurepip \
    --without-mimalloc \
    --enable-ipv6 \
    --with-pymalloc \
    > configure.log 2>&1 || { tail -40 configure.log; tail -60 config.log; exit 1; }

# The built-in modules (Modules/config.c through makesetup), then what the
# host Python generates: the frozen modules and their deep-frozen code.
cp "$ROOT/tools/python-Setup.local" Modules/Setup.local
make -s Makefile > make.log 2>&1 || { tail -30 make.log; exit 1; }
make -s Modules/config.c Python/frozen_modules/getpath.h Python/deepfreeze/deepfreeze.c \
  >> make.log 2>&1 || { tail -30 make.log; exit 1; }
make -s $(sed -n '/^FROZEN_FILES_OUT =/,/^# End FROZEN_FILES_OUT/p' Makefile | grep -o 'Python/frozen_modules/[^ ]*\.h') \
  >> make.log 2>&1 || { tail -30 make.log; exit 1; }

cp pyconfig.h Makefile "$OUT/"
if [ -n "$GEN" ]; then
  rm -rf "$GEN"
  mkdir -p "$GEN/Python"
  cp Modules/config.c Makefile "$GEN/"
  cp -r Python/frozen_modules Python/deepfreeze "$GEN/Python/"
fi
