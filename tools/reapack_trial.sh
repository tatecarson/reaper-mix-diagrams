#!/bin/sh
# Trial-installs the MUS 109 Mix Diagrams package through ReaPack in a private REAPER
# instance, before students are told to install it that way (bead mix-hy9.10).
#
# Usage, from anywhere:
#   tools/reapack_trial.sh [checkout-dir]
# Prints the trial's PASS/FAIL/INFO lines. Exit 0 = every check passed, 1 = a check
# failed, REAPER timed out, or no result was written.
#
# How it stays private: like tests/run_isolated.sh it starts REAPER with -newinst and
# its own -cfgfile, so it never touches a REAPER that is already open. Unlike the test
# runner, the Scripts and Effects folders are NOT linked to the real resource folder:
# ReaPack installs into them, so they are the private instance's own. Only ReaImGui's
# imgui.lua is copied in (the panel needs it) and UserPlugins is linked (ReaPack and
# ReaImGui load from there; ReaPack checks that it runs from the resource folder and
# accepts the link). ReaPack's own files (reapack.ini, ReaPack/registry.db) live in the
# private folder too, so Tate's repositories and installed packages are never changed.
#
# What it exercises: tools/make_index.sh builds an index whose files are this checkout's
# (file:// URLs), tools/reapack_trial.lua adds it as a repository through ReaPack's
# ReaScript API and ReaPack downloads and installs the package with auto-install on.
# What it doesn't: the Browse packages window (right-click > Install > Apply), which
# needs hands, and downloading over the internet.
#
# MIX_TRIAL_INDEX_URL=<url> installs from that index instead (for example the published
# https://raw.githubusercontent.com/tatecarson/reaper-mix-diagrams/main/index.xml), which
# also exercises the downloads over the internet. The installed files are still compared
# with the checkout, so check out the commit the index's tag points at.
# MIX_TRIAL_KEEP=1 keeps the private folder and prints its path.
set -u
HERE="$(cd "$(dirname "$0")" && pwd -P)"
CHECKOUT="${1:-$HERE/..}"
CHECKOUT="$(cd "$CHECKOUT" && pwd -P)"
SRC="$HOME/Library/Application Support/REAPER"
RES="$(mktemp -d /tmp/mix-reapack-trial.XXXXXX)"
OUT="$RES/trial.txt"
rm -f "$OUT"

cp "$SRC/reaper.ini" "$RES/" 2>/dev/null || :
for f in reaper-license.rk reaper-reginfo2.ini reaper-extstate.ini; do
  [ -e "$SRC/$f" ] && cp "$SRC/$f" "$RES/"
done
# Plugin caches: without them the private instance rescans every plugin (minutes).
for f in "$SRC"/reaper-vstplugins*.ini "$SRC"/reaper-auplugins*.ini "$SRC"/reaper-clap-*.ini \
         "$SRC"/reaper-jsfx.ini "$SRC"/reaper-fxtags.ini; do
  [ -e "$f" ] && cp "$f" "$RES/"
done
[ -e "$SRC/UserPlugins" ] && ln -s "$SRC/UserPlugins" "$RES/UserPlugins"
[ -d "$SRC/ReaImGui" ] && cp -R "$SRC/ReaImGui" "$RES/ReaImGui"
if [ -d "$SRC/Scripts/ReaTeam Extensions/API" ]; then
  mkdir -p "$RES/Scripts/ReaTeam Extensions"
  cp -R "$SRC/Scripts/ReaTeam Extensions/API" "$RES/Scripts/ReaTeam Extensions/API"
fi
# A ReaPack with no configuration shows its "Manage repositories" window on first run,
# which stops scripts until someone clicks OK. Say "configured, no repositories".
printf '[general]\nversion=4\n' > "$RES/reapack.ini"

# The index, with every file downloaded from this checkout, unless MIX_TRIAL_INDEX_URL names one.
if [ -n "${MIX_TRIAL_INDEX_URL:-}" ]; then
  URL="$MIX_TRIAL_INDEX_URL"
else
  "$HERE/make_index.sh" "file://$CHECKOUT" > "$RES/index.xml" || { echo "Could not build index.xml" >&2; exit 1; }
  URL="file://$RES/index.xml"
fi

MIX_TRIAL_RES="$RES" MIX_TRIAL_URL="$URL" MIX_TRIAL_OUT="$OUT" MIX_TRIAL_REPO="$CHECKOUT" \
MIX_TEST_QUIT=1 /Applications/REAPER.app/Contents/MacOS/REAPER \
  -cfgfile "$RES/reaper.ini" -newinst -nosplash -new "$HERE/reapack_trial.lua" >/dev/null 2>&1 &
PID=$!

i=0
while kill -0 "$PID" 2>/dev/null; do
  i=$((i + 1))
  if [ "$i" -gt 180 ]; then
    kill "$PID" 2>/dev/null; sleep 2; kill -9 "$PID" 2>/dev/null
    echo "TIMEOUT: the private REAPER did not quit within 3 minutes (pid $PID killed). Private folder: $RES"
    [ -f "$OUT" ] && cat "$OUT"
    exit 1
  fi
  sleep 1
done

if [ ! -f "$OUT" ]; then
  echo "NO RESULT: the private REAPER quit without writing a result. Private folder: $RES"
  exit 1
fi
cat "$OUT"
status=0
grep -q '^FAIL ' "$OUT" && status=1
if [ "${MIX_TRIAL_KEEP:-0}" = 1 ]; then
  echo "Private folder kept: $RES"
else
  rm -rf "$RES"
fi
exit $status
