#!/bin/sh
set -eu

[ "$#" -eq 3 ] || { echo "usage: $0 JOB_DIR SCRIPT COMPLETION_FILE" >&2; exit 2; }
root=$(cd "$(dirname "$0")" && pwd -P)
job=$(cd "$1" && pwd -P)
script=$2
completion=$3
tart="$root/tools/tart.app/Contents/MacOS/tart"
export TART_HOME="$root/tart"
vm=matchlab-reaper
lock="$root/.render-job"
mkdir "$lock" 2>/dev/null || { echo "A REAPER VM render job is already running." >&2; exit 1; }
vm_pid=
cleanup() {
  if [ -n "$vm_pid" ] && kill -0 "$vm_pid" 2>/dev/null; then
    "$tart" stop "$vm" || :
    wait "$vm_pid" || :
  fi
  rmdir "$lock"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if "$tart" get "$vm" --format json | /usr/bin/grep -Eq '"Running" *: *true'; then
  echo "Stop $vm before running an automated render job." >&2
  exit 1
fi

"$tart" run --no-graphics --net-host --no-clipboard --dir="job:$job" "$vm" >"$job/vm.log" 2>&1 &
vm_pid=$!
echo "Booting the REAPER test VM."
tries=0
until "$tart" exec "$vm" /usr/bin/true >"$job/vm-agent.log" 2>&1; do
  if ! kill -0 "$vm_pid" 2>/dev/null; then
    cat "$job/vm.log" >&2
    exit 1
  fi
  tries=$((tries + 1))
  [ "$tries" -le 60 ] || { cat "$job/vm-agent.log" >&2; exit 1; }
  sleep 2
done

"$tart" exec -i "$vm" /bin/sh -s -- "$script" "$completion" <<'GUEST'
set -eu
job='/Volumes/My Shared Files/job'
script=$1
completion=$2
mkdir -p "$job/resource" "$job/noplugins"
cat > "$job/resource/reaper.ini" <<EOF
[reaper]
vstpath_arm64=$job/noplugins
vstpath=$job/noplugins
clap_path_macos-aarch64=$job/noplugins
lv2path_mac=$job/noplugins
verchk=0
splash=0
coreaudiobs=512
coreaudioindevnew=<none>
coreaudiooutdevnew=<none>
coreaudiosrateuse=0
offlineinact=1
EOF
/usr/bin/open -n -a /Applications/REAPER.app --stderr "$job/reaper-stderr.log" --args \
  -cfgfile "$job/resource/reaper.ini" -newinst -nosplash -new "$job/$script"
tries=0
until [ -f "$job/$completion" ]; do
  tries=$((tries + 1))
  if [ "$tries" -gt 150 ]; then
    echo "Guest REAPER did not finish. See the job folder for details." >&2
    exit 1
  fi
  sleep 2
done
GUEST
