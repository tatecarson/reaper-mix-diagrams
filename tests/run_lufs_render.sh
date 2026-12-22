#!/bin/sh
# Run the real-render branch of the standalone LUFS spike in the REAPER VM.
set -eu
tests=$(cd "$(dirname "$0")" && pwd -P)
runner="${REAPER_VM_ROOT:-/Volumes/Samples/REAPER-Test-VM}/reaper-vm"
[ -x "$runner" ] || { echo "REAPER test VM unavailable at $runner. Connect the Samples drive or set REAPER_VM_ROOT." >&2; exit 1; }
if [ "$#" -gt 1 ]; then echo "usage: $0 [OUTDIR]" >&2; exit 2; fi
if [ "$#" -eq 1 ]; then
  mkdir "$1"
  out=$(cd "$1" && pwd -P)
else
  mkdir -p "$tests/tmp"
  out=$(mktemp -d "$tests/tmp/lufs-render.XXXXXX")
fi
cp -f "$tests/lufs_spike.lua" "$out/"
cat > "$out/render.lua" <<'LUA'
MIX_LUFS_RENDER = true
dofile('/Volumes/My Shared Files/job/lufs_spike.lua')
LUA
"$runner" run "$out" render.lua tmp/lufs-render-done --label "Mix Diagrams LUFS render"
cat "$out/tmp/lufs_spike.txt"
echo "Results: $out/tmp"
[ -s "$out/tmp/lufs_render/stem.wav" ]
