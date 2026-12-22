#!/usr/bin/env bash
# E1: run coords_check.R for each robot DPI mode at each display scale, with the three probes
# started fresh at that scale. The display goes back to its starting scale however this ends.
#   stress/dpi/coords_run.sh <out-dir> [scales...]
set -u
here="$(cd "$(dirname "$0")" && pwd)"
out="$1"; shift
[ $# -gt 0 ] && scales=("$@") || scales=(100 125 175)
rscript="${RSCRIPT:-/c/Program Files/R/R-4.5.2/bin/Rscript.exe}"
scale_exe="$here/build/dpiscale.exe"
mkdir -p "$out"
orig=$("$scale_exe" get | sed -n 's/^current=\([0-9]*\).*/\1/p')
pids=()
cleanup() { for p in "${pids[@]}"; do kill "$p" 2>/dev/null; done; "$scale_exe" set "$orig" >/dev/null; echo "restored: $("$scale_exe" get)"; }
trap cleanup EXIT
trap 'exit 130' INT TERM
for s in "${scales[@]}"; do
  "$scale_exe" set "$s" || exit 3
  sleep 3
  pids=()
  for t in unaware system pmv2; do
    "$here/build/dpi-probe-$t.exe" --log "$(cygpath -w "$out/probe-$t-$s.jsonl")" --x 40 --y 40 & pids+=($!)
  done
  sleep 3
  mkdir -p "$out/$s"
  for r in unaware system per_monitor per_monitor_v2; do
    "$rscript" "$here/coords_check.R" --robot "$r" --out "$(cygpath -m "$out/$s")" 2>&1 | tail -4
  done
  for p in "${pids[@]}"; do kill "$p" 2>/dev/null; done
  sleep 1
done
