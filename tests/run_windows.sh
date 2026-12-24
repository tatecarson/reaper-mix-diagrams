#!/bin/sh
# Run tests/Run_tests.lua in the Windows 11 VM on the Samples drive. Never automatic: CLAUDE.md
# (Build & Test, Windows) says when it's worth it.
#
# Usage, from the root of any checkout of this repo:
#   /path/to/tests/run_windows.sh [checkout-dir] [out-dir]
# Prints the PASS/FAIL counts and the FAIL lines. Exit 0 = every test passed, 1 = a test failed
# or there are no results. The checkout is only read: results.txt and tests/tmp land in
# out-dir/checkout/tests (a new temporary folder unless given).
#
# reaper-vm's Windows scripts start Windows from its clean copy, wait their turn and shut it
# down (source: ~/Developer/reaper-vm, windows/). MIX_TEST_* settings are passed on. Also:
# SHOTS=1 (a screenshot every few seconds), LIMIT (seconds, 900), REAPER_VM_WAIT, REAPER_VM_ROOT.
set -eu
CHECKOUT="$(cd "${1:-$PWD}" && pwd -P)"
OUT="${2:-$(mktemp -d "${TMPDIR:-/tmp}/mix-tests-windows.XXXXXX")}"
RUN="${REAPER_VM_ROOT:-/Volumes/Samples/REAPER-Test-VM}/windows/run-script.sh"
[ -x "$RUN" ] || { echo "The Windows VM is unavailable: $RUN was not found. Connect the Samples drive. Nothing ran." >&2; exit 1; }
J="$(mktemp -d)"
trap 'rm -rf "$J"' EXIT; trap 'exit 130' INT TERM HUP
# The checkout, without git, beads, release ZIPs or an earlier run's output.
rsync -a --exclude=/.git --exclude=/.beads --exclude=/dist \
  --exclude=/tests/tmp --exclude=/tests/results.txt "$CHECKOUT/" "$J/checkout/"
# cmd.exe lines: set "NAME=value" for each setting.
ENV_CMD="set MIX_TEST_QUIT=1$(env | sed -n 's/^\(MIX_TEST_[A-Z]*=.*\)/ \& set "\1"/p' | tr -d '\n')"
# The suite takes about 5 minutes here, past run-script.sh's own limit of 300 s.
export ENV_CMD LABEL="Mix Diagrams tests on Windows ($CHECKOUT)" LIMIT="${LIMIT:-900}"
status=0
"$RUN" "$J" checkout/tests/Run_tests.lua checkout/tests/results.txt "$OUT" || status=$?
R="$OUT/checkout/tests/results.txt"
echo "Output: $OUT" >&2
[ "$status" = 0 ] && [ -s "$R" ] || { echo "NO RESULTS (exit $status). The screen at the end: $OUT/end.png"; exit 1; }
echo "PASS $(grep -c '^PASS' "$R" || :)  FAIL $(grep -c '^FAIL' "$R" || :)"
! grep '^FAIL' "$R"
