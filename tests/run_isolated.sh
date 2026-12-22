#!/bin/sh
# Run tests/Run_tests.lua in the headless REAPER test VM on the Samples drive (bead
# mix-92l), so no REAPER opens on this Mac, a REAPER that is already open is never
# touched, and several checkouts can test at once (they take turns in the VM).
#
# Usage, from the root of any checkout of this repo:
#   /path/to/tests/run_isolated.sh [checkout-dir]
# Prints tests/results.txt of that checkout. Exit 0 = run finished (read the results for
# FAIL lines), 1 = no results: the run timed out, failed, or the VM is unavailable.
#
# The VM is driven by reaper-vm on that drive, which other projects share (its README.md is
# beside it; source: ~/Developer/reaper-vm). The checkout is copied into a job folder that
# the guest sees, with ReaImGui copied from this Mac's REAPER. Afterward
# tests/results.txt and tests/tmp/ come back into the checkout. MIX_TEST_* settings are
# passed to the guest. With MIX_TEST_HOLD, a screenshot of the guest screen comes back as
# tests/tmp/vm-screenshot.png. MIX_VM_KEEP=1 keeps the job folder (it is always kept when
# the run fails). Other settings: REAPER_VM_ROOT, REAPER_VM_WAIT (seconds to wait for a turn).
#
# MIX_TEST_HOST=1 runs the suite in a private REAPER instance on this Mac instead (-newinst
# with its own resource folder), as before the VM.
set -u
CHECKOUT="${1:-$PWD}"
CHECKOUT="$(cd "$CHECKOUT" && pwd -P)"

run_on_host() {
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
  exit 0
}

[ "${MIX_TEST_HOST:-0}" = 1 ] && run_on_host

VM="${REAPER_VM_ROOT:-/Volumes/Samples/REAPER-Test-VM}/reaper-vm"
if [ ! -x "$VM" ]; then
  echo "The REAPER test VM is unavailable: $VM was not found. Connect the Samples drive." >&2
  echo "Nothing ran. (MIX_TEST_HOST=1 runs the tests in a private REAPER on this Mac instead.)" >&2
  exit 1
fi
JOB="$(mktemp -d "${TMPDIR:-/tmp}/mix-tests-vm.XXXXXX")"
# The checkout, without git, beads, release ZIPs or an earlier run's output.
rsync -a --exclude=/.git --exclude=/.beads --exclude=/dist \
  --exclude=/tests/tmp --exclude=/tests/results.txt "$CHECKOUT/" "$JOB/checkout/" ||
  { echo "Could not copy $CHECKOUT into $JOB"; exit 1; }
rm -f "$CHECKOUT/tests/results.txt"

# The guest needs no MIX_TEST_QUIT (the VM stops after the run), but it keeps the run the
# same as on the host. The guest screen is 1024 x 768, so a held panel is narrower there.
if [ -n "${MIX_TEST_HOLD:-}" ]; then
  : "${MIX_TEST_WIDTH:=950}" "${MIX_TEST_HEIGHT:=600}"
  export MIX_TEST_WIDTH MIX_TEST_HEIGHT
fi
started=$(date +%s)
MIX_TEST_QUIT=1 "$VM" run "$JOB" checkout/tests/Run_tests.lua checkout/tests/results.txt \
  --with reaimgui --env 'MIX_*' --timeout 600 --label "Mix Diagrams tests ($CHECKOUT)"
status=$?
echo "The VM run took $(( $(date +%s) - started )) s." >&2

# The job folder has the only copy until everything is back in the checkout.
bring_back() {
  "$@" && return
  echo "Could not copy the results into $CHECKOUT. They are in the job folder: $JOB"
  exit 1
}
if [ -d "$JOB/checkout/tests/tmp" ]; then
  bring_back mkdir -p "$CHECKOUT/tests/tmp"
  bring_back rsync -a "$JOB/checkout/tests/tmp/" "$CHECKOUT/tests/tmp/"
fi
if [ -f "$JOB/shots/panel.png" ]; then
  bring_back mkdir -p "$CHECKOUT/tests/tmp"
  bring_back cp -f "$JOB/shots/panel.png" "$CHECKOUT/tests/tmp/vm-screenshot.png"
  echo "Screenshot of the guest screen: $CHECKOUT/tests/tmp/vm-screenshot.png" >&2
fi
if [ -f "$JOB/checkout/tests/results.txt" ]; then
  bring_back cp -f "$JOB/checkout/tests/results.txt" "$CHECKOUT/tests/results.txt"
  cat "$CHECKOUT/tests/results.txt"
fi
if [ "$status" -ne 0 ]; then
  echo "The VM run failed or timed out (exit $status), so any results are incomplete. Logs are in the job folder: $JOB"
  exit 1
fi
if [ ! -f "$JOB/checkout/tests/results.txt" ]; then
  echo "NO RESULTS: the VM run ended without writing tests/results.txt. Job folder: $JOB"
  exit 1
fi
if [ "${MIX_VM_KEEP:-0}" = 1 ]; then echo "Job folder kept: $JOB" >&2; else rm -rf "$JOB"; fi
exit 0
