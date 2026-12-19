#!/bin/bash
# The port's patches are commits over each third-party release, as in
# renpy-w10m. This script makes the tree to change them in:
#
#   bash tools/patch-tree.sh python      work/src/python: the release, tagged
#                                        pristine, with patches/python/* applied
#                                        as commits
#   bash tools/patch-tree.sh --export python
#                                        writes the commits after pristine back
#                                        to patches/python
#
# tools/sources.py applies patches/<name>/*.patch to its own copy of the
# source (the `patches` of [<name>] in sources.toml); this tree is only where they
# are made.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tools/env.sh"
cd "$ROOT"

EXPORT=0
[ "${1:-}" = --export ] && { EXPORT=1; shift; }
NAME="$1"
[ -n "$NAME" ] || { echo "usage: $0 [--export] NAME" >&2; exit 2; }
TREE="$ROOT/work/src/$NAME"
PATCHES="$ROOT/patches/$NAME"

if [ $EXPORT = 1 ]; then
  mkdir -p "$PATCHES"
  rm -f "$PATCHES"/*.patch
  git -C "$TREE" format-patch -q --no-signature --zero-commit -N -o "$PATCHES" pristine..HEAD
  ls "$PATCHES"
  # sources.toml lists the patches by name: the list in [NAME] is rewritten
  # to match.
  python3 - "$NAME" <<'PY'
import os, re, sys
name = sys.argv[1]
files = sorted(f for f in os.listdir(f"patches/{name}") if f.endswith(".patch"))
path = "sources.toml"
text = open(path, encoding="utf-8").read()
head, sep, rest = text.partition(f"[{name}]\n")
assert sep, f"no [{name}] in {path}"
body, nxt, tail = rest.partition("\n[")
body = re.sub(r"\npatches = \[[^\]]*\]", "", "\n" + body)[1:]
if files:
    body = body.rstrip("\n") + "\npatches = [\n" + "".join(f'    "patches/{name}/{f}",\n' for f in files) + "]\n"
open(path, "w", encoding="utf-8", newline="\n").write(head + sep + body + nxt + tail)
PY
  exit 0
fi

[ -e "$TREE" ] && { echo "$TREE exists; remove it to start again" >&2; exit 1; }

# The pristine release, as tools/sources.py downloads it (sources.toml
# names it), without the patches.
python3 tools/sources.py --pristine "$NAME" "$TREE"
cd "$TREE"
git init -q
git config core.autocrlf false
git add -A -f
git -c user.name=pristine -c user.email=pristine@localhost commit -q -m "$NAME release"
git tag pristine
if ls "$PATCHES"/*.patch >/dev/null 2>&1; then
  git -c user.name="Ilya Vysotsky" -c user.email=il.mohoff2016@yandex.ru am -q "$PATCHES"/*.patch
fi
git log --oneline | head
