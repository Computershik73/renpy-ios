#!/bin/bash
# Ren'Py's tree is a git worktree of a Ren'Py checkout at engine/renpy, on
# branch ios-port, which starts at the Ren'Py commit patches/renpy/BASE
# names. This writes the branch's commits back to patches/renpy:
#
#   bash tools/export-renpy-patches.sh
#
# The first 17 are renpy-w10m's (Windows 10 Mobile, and the fixes it brought
# that every platform has), the rest iOS's.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
BASE="$(cat patches/renpy/BASE)"
GIT=git
OUT="$ROOT/patches/renpy"
# In WSL, engine/renpy is a worktree of a checkout on Windows: Windows' git,
# given a Windows path to write to.
if ! git -C engine/renpy rev-parse >/dev/null 2>&1; then
  GIT="/mnt/c/Program Files/Git/cmd/git.exe"
  OUT="$(wslpath -w "$OUT")"
fi
rm -f patches/renpy/*.patch
"$GIT" -C engine/renpy format-patch -q --no-signature --zero-commit -N -o "$OUT" "$BASE..ios-port"
ls patches/renpy
