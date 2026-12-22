#!/bin/sh
# Trial-installs the MUS 109 Mix Diagrams package through ReaPack in the headless REAPER
# test VM on the Samples drive (beads mix-hy9.10, mix-92l), so nothing opens on this Mac.
#
# Usage, from anywhere:
#   tools/reapack_trial.sh [checkout-dir]
# Prints the trial's PASS/FAIL/INFO lines. Exit 0 = every check passed, 1 = a check
# failed, REAPER timed out, the VM is unavailable, or no result was written.
#
# The VM is driven by reaper-vm on that drive (its README.md is beside it). The guest's
# REAPER starts with a blank resource folder in the job folder, holding only ReaPack and
# ReaImGui (copied from this Mac's REAPER) and a reapack.ini, so ReaPack installs into
# empty Scripts and Effects folders and Tate's own REAPER is never changed.
#
# What it exercises: tools/make_index.sh builds an index whose files are this checkout's
# (file:// URLs in the guest), tools/reapack_trial.lua adds it as a repository through ReaPack's
# ReaScript API and ReaPack downloads and installs the package with auto-install on.
# What it doesn't: the Browse packages window (right-click > Install > Apply), which
# needs hands, and downloading over the internet.
#
# MIX_TRIAL_INDEX_URL=<url> installs from that index instead (for example the published
# https://raw.githubusercontent.com/tatecarson/reaper-mix-diagrams/main/index.xml), which
# also exercises the downloads over the internet (the guest has none otherwise). The installed files are still compared
# with the checkout, so check out the commit the index's tag points at.
# MIX_TRIAL_KEEP=1 keeps the job folder and prints its path.
#
# MIX_TEST_HOST=1 runs the trial in a private REAPER instance on this Mac instead.
set -u
HERE="$(cd "$(dirname "$0")" && pwd -P)"
CHECKOUT="${1:-$HERE/..}"
CHECKOUT="$(cd "$CHECKOUT" && pwd -P)"
SRC="$HOME/Library/Application Support/REAPER"
# The index lists the files of the checkout it is in, so it comes from the one on trial.
if [ -z "${MIX_TRIAL_INDEX_URL:-}" ] && [ ! -x "$CHECKOUT/tools/make_index.sh" ]; then
  echo "$CHECKOUT has no tools/make_index.sh, so its index can't be built. Nothing ran." >&2
  exit 1
fi

# A ReaPack with no configuration shows its "Manage repositories" window on first run,
# which stops scripts until someone clicks OK. Say "configured, no repositories".
configure_reapack() { printf '[general]\nversion=4\n' > "$1/reapack.ini"; }

# Prints the result file and ends the script. $1: the folder to remove, or keep.
report() {
  if [ ! -f "$OUT" ]; then
    echo "NO RESULT: REAPER did not write a result. Folder: $1"
    exit 1
  fi
  cat "$OUT"
  status=0
  grep -q '^FAIL ' "$OUT" && status=1
  if [ "${MIX_TRIAL_KEEP:-0}" = 1 ]; then echo "Folder kept: $1"; else rm -rf "$1"; fi
  exit $status
}

run_on_host() {
  RES="$(mktemp -d /tmp/mix-reapack-trial.XXXXXX)"
  OUT="$RES/trial.txt"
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
  configure_reapack "$RES"

  # The index, with every file downloaded from this checkout, unless MIX_TRIAL_INDEX_URL names one.
  if [ -n "${MIX_TRIAL_INDEX_URL:-}" ]; then
    URL="$MIX_TRIAL_INDEX_URL"
  else
    "$CHECKOUT/tools/make_index.sh" "file://$CHECKOUT" > "$RES/index.xml" || { echo "Could not build index.xml" >&2; exit 1; }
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
  report "$RES"
}

[ "${MIX_TEST_HOST:-0}" = 1 ] && run_on_host

VM="${REAPER_VM_ROOT:-/Volumes/Samples/REAPER-Test-VM}/reaper-vm"
if [ ! -x "$VM" ]; then
  echo "The REAPER test VM is unavailable: $VM was not found. Connect the Samples drive." >&2
  echo "Nothing ran. (MIX_TEST_HOST=1 runs the trial in a private REAPER on this Mac instead.)" >&2
  exit 1
fi
JOB="$(mktemp -d "${TMPDIR:-/tmp}/mix-reapack-vm.XXXXXX")"
OUT="$JOB/trial.txt"
GUEST='/Volumes/My Shared Files/job'
mkdir -p "$JOB/resource" "$JOB/checkout"
cp "$CHECKOUT"/*.lua "$CHECKOUT"/*.jsfx "$JOB/checkout/"
cp "$HERE/reapack_trial.lua" "$JOB/"
configure_reapack "$JOB/resource"

if [ -n "${MIX_TRIAL_INDEX_URL:-}" ]; then
  URL="$MIX_TRIAL_INDEX_URL"
  internet=--internet
else
  # %20: the guest's folder has spaces, and these are URLs.
  base='file:///Volumes/My%20Shared%20Files/job'
  "$CHECKOUT/tools/make_index.sh" "$base/checkout" > "$JOB/index.xml" || { echo "Could not build index.xml" >&2; exit 1; }
  URL="$base/index.xml"
  internet=
fi

# trial.txt grows as the trial goes, so the end is a file of its own.
"$VM" run "$JOB" reapack_trial.lua trial.done --with reapack --with reaimgui $internet \
  --env "MIX_TRIAL_URL=$URL" --env "MIX_TRIAL_OUT=$GUEST/trial.txt" --env "MIX_TRIAL_REPO=$GUEST/checkout" \
  --env "MIX_TRIAL_DONE=$GUEST/trial.done" --label "Mix Diagrams ReaPack trial ($CHECKOUT)" || {
    echo "The VM run failed or timed out. Job folder: $JOB"
    [ -f "$OUT" ] && cat "$OUT"
    exit 1
  }
report "$JOB"
