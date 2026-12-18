#!/bin/sh
# Run tests/Run_tests.lua in a private REAPER instance (-newinst with its own
# resource folder), so it never touches a REAPER that is already open and
# several checkouts can run tests at the same time.
#
# Usage, from the root of any checkout of this repo:
#   /path/to/tests/run_isolated.sh [checkout-dir]
# Prints tests/results.txt of that checkout. Exit 0 = run finished (read the
# results for FAIL lines), 1 = timed out (the instance is killed).
set -u
CHECKOUT="${1:-$PWD}"
CHECKOUT="$(cd "$CHECKOUT" && pwd -P)"
SRC="$HOME/Library/Application Support/REAPER"
RES="$(mktemp -d /tmp/mix-diagrams-reaper.XXXXXX)"

cp "$SRC/reaper.ini" "$RES/" 2>/dev/null || :
for f in reaper-license.rk reaper-reginfo2.ini reaper-extstate.ini; do
  [ -e "$SRC/$f" ] && cp "$SRC/$f" "$RES/"
done
# Plugin caches: without them the private instance rescans every plugin (minutes).
# Copied, not linked, so the private instance can't rewrite the user's caches.
for f in "$SRC"/reaper-vstplugins*.ini "$SRC"/reaper-auplugins*.ini "$SRC"/reaper-clap-*.ini \
         "$SRC"/reaper-jsfx.ini "$SRC"/reaper-fxtags.ini; do
  [ -e "$f" ] && cp "$f" "$RES/"
done
for d in UserPlugins Scripts Effects ColorThemes; do
  [ -e "$SRC/$d" ] && ln -s "$SRC/$d" "$RES/$d"
done
# ReaImGui/ holds ImGui window and docking state: copy it so tests don't change the user's.
[ -d "$SRC/ReaImGui" ] && cp -R "$SRC/ReaImGui" "$RES/ReaImGui"
rm -f "$CHECKOUT/tests/results.txt"

MIX_TEST_QUIT=1 /Applications/REAPER.app/Contents/MacOS/REAPER \
  -cfgfile "$RES/reaper.ini" -newinst -nosplash -new \
  "$CHECKOUT/tests/Run_tests.lua" >/dev/null 2>&1 &
PID=$!

i=0
while kill -0 "$PID" 2>/dev/null; do
  i=$((i + 1))
  if [ "$i" -gt 300 ]; then   # 10 minutes
    kill "$PID" 2>/dev/null; sleep 2; kill -9 "$PID" 2>/dev/null
    echo "TIMEOUT: REAPER did not quit within 10 minutes (pid $PID killed)."
    [ -f "$CHECKOUT/tests/results.txt" ] && cat "$CHECKOUT/tests/results.txt"
    rm -rf "$RES"
    exit 1
  fi
  sleep 2
done
rm -rf "$RES"
if [ -f "$CHECKOUT/tests/results.txt" ]; then
  cat "$CHECKOUT/tests/results.txt"
else
  echo "NO RESULTS: REAPER exited without writing tests/results.txt"
  exit 1
fi
