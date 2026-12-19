#!/bin/bash
# Builds Ren'Py for iOS with Theos, inside WSL or on Linux:
#
#   bash tools/build.sh            everything: the debs and the ipa
#   bash tools/build.sh TARGET...  Theos make targets instead of `package`
#                                  (all, clean, ...)
#
# 1. tools/sources.py: the third-party sources (sources.toml), downloaded,
#    checked and patched once;
# 2. tools/prepare.mk: what Theos's build needs made first -- headers,
#    Python's configure, OpenSSL, libffi, xz and FFmpeg, Cython's C, the
#    staged bundle, the icons;
# 3. Theos (Makefile): the libraries, the app, the rootful deb; then
#    tools/package.sh: the rootless deb, the ipa, the checks.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tools/env.sh"
cd "$ROOT"

python3 tools/sources.py
make -f tools/prepare.mk -j "$RENPY_IOS_JOBS"
exec make -j "$RENPY_IOS_JOBS" "${@:-package}"
