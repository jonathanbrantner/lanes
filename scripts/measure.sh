#!/bin/bash
# Measures a release build of Lanes: footprint, CPU, wakeups, launch and panel open time, and the
# time of each collector. Prints median and median absolute deviation over several runs.
# The app copy takes focus when it opens a panel. Usage: scripts/measure.sh [runs] [out.json]
# ONLY=closed measures just the closed app (about 70 s a run, no panel), ONLY=panel just the panel.
ONLY="${ONLY:-all}"
set -euo pipefail
cd "$(dirname "$0")/.."
RUNS="${1:-5}"
OUT="${2:-build/measure.json}"
swift build -c release >/dev/null
BIN="$(swift build -c release --show-bin-path)"
RAW="$(mktemp)"; LOG="$(mktemp)"
trap 'rm -f "$RAW" "$LOG"; [ -n "${P:-}" ] && kill "$P" 2>/dev/null || true' EXIT
export LANES_DISABLE_UPDATES=1 LANES_NO_BLE=1 LANES_NO_LOGI=1 LANES_PIN=1 LANES_TIMING=1

start() { env "$@" "$BIN/SystemMonitorApp" >/dev/null 2>"$LOG" & P=$!; }
stop() { kill "$P"; wait "$P" 2>/dev/null || true; P=""; }
usage() { "$BIN/powermon" --usage "$P"; }
window() { # $1 = name, $2 = seconds
    read -r c0 w0 _ <<<"$(usage)"; sleep "$2"; read -r c1 w1 f <<<"$(usage)"
    awk -v n="$1" -v s="$2" -v c0="$c0" -v c1="$c1" -v w0="$w0" -v w1="$w1" -v f="$f" \
        'BEGIN { printf "%s_cpu_ms_per_s %.3f\n%s_wakeups_per_s %.3f\n%s_footprint_mb %.2f\n", n, (c1-c0)/s, n, (w1-w0)/s, n, f }' >>"$RAW"
}

for run in $(seq 1 "$RUNS"); do
    echo "run $run: closed, level $(sysctl -n kern.memorystatus_vm_pressure_level), load $(sysctl -n vm.loadavg)" >&2
    if [ "$ONLY" != panel ]; then start; sleep 10; window closed 60; grep launch_ms "$LOG" >>"$RAW"; stop; fi
    [ "$ONLY" = closed ] && continue
    for page in main memory cpu gpu; do
        start LANES_OPEN="$page"; sleep 6; window "$page" 30
        sed -n "s/^open_ms/${page}_open_ms/p" "$LOG" >>"$RAW"; stop
    done
    start LANES_OPEN=memory LANES_CLOSE_AFTER=5; sleep 20; read -r _ _ f <<<"$(usage)"; echo "after_close_footprint_mb $f" >>"$RAW"; stop
    "$BIN/powermon" --bench | sed 's/^\([a-z_]*\)/collector_\1_us/' >>"$RAW"
done
echo "binary_kb $(($(stat -f %z "$BIN/SystemMonitorApp") / 1024))" >>"$RAW"

mkdir -p "$(dirname "$OUT")"
python3 -I - "$RAW" "$OUT" <<'PY'
import json, statistics, sys
values = {}
for line in open(sys.argv[1]):
    name, v = line.split()
    values.setdefault(name, []).append(float(v))
out = {n: {"median": statistics.median(v), "mad": statistics.median([abs(x - statistics.median(v)) for x in v]), "runs": v}
       for n, v in values.items()}
json.dump(out, open(sys.argv[2], "w"), indent=1)
for n, r in out.items():
    print(f'{n:32} {r["median"]:10.2f}  ±{r["mad"]:.2f}')
PY
