#!/bin/bash
# Runs the app on the device and fetches what it says:
#
#   bash tools/ios-run.sh [SECONDS] [ENV...]
#
# ENV are NAME=value lines for Documents/RenPy/env.txt (RENPY_IOS_GAME=tutorial,
# RENPY_IOS_TEST_START=the_question); none clears it. screenshot.txt asks for
# a screenshot every 5 s. After SECONDS (60) the logs, the screenshot and any
# new crash report go to build/run/.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tools/device.sh"
SECS="${1:-60}"
shift || true
DATA=/var/mobile/Documents/RenPy
OUT="$ROOT/build/run"
rm -rf "$OUT"
mkdir -p "$OUT"

ENVS="$(printf '%s\n' "$@")"
dev_ssh "killall -9 RenPy 2>/dev/null; sleep 1; mkdir -p $DATA && printf '%s' '$ENVS' > $DATA/env.txt && touch $DATA/screenshot.txt &&
  rm -f $DATA/screenshot.png $DATA/traceback.txt $DATA/errors.txt && chown -R mobile:mobile $DATA &&
  ls /var/mobile/Library/Logs/CrashReporter/ > /var/tmp/renpy-crashes-before 2>/dev/null; true"
sleep 3
dev_ssh 'su mobile -c "activator send ru.computershik.renpy" 2>&1 || true'
echo "running for $SECS s"
sleep "$SECS"
for f in renpy-ios.log log.txt traceback.txt errors.txt screenshot.png; do
  dev_get "$DATA/$f" "$OUT/$f" 2>/dev/null || true
done
dev_ssh "cd /var/mobile/Library/Logs/CrashReporter/ && ls | grep -i renpy | grep -v -F -f /var/tmp/renpy-crashes-before" > "$OUT/crashes.txt" 2>/dev/null || true
for c in $(cat "$OUT/crashes.txt"); do dev_get "/var/mobile/Library/Logs/CrashReporter/$c" "$OUT/$c" || true; done
dev_ssh 'ps ax | grep -v grep | grep RenPy || echo "(not running)"'
ls "$OUT"
