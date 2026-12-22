#!/usr/bin/env bash
# E1: run probe_run.R for every robot DPI mode at every display scale, then once more with the
# probes started at 100% and the scale changed under them. The display goes back to the scale
# it had at the start however the script ends.
#   stress/dpi/run_matrix.sh <out-dir> <templates-dir> [scales...]
# LIVE_ONLY=1 skips the runs with the probes started at each scale.
# The live probes are started from this script: probes that probe_run.R --phase start launched
# were gone by the time the next R process looked for them.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
out="$1"; tpl="$2"; shift 2

[ $# -gt 0 ] && scales=("$@") || scales=(100 125 150 175)
rscript="${RSCRIPT:-/c/Program Files/R/R-4.5.2/bin/Rscript.exe}"
scale_exe="$here/build/dpiscale.exe"
mkdir -p "$out"
orig=$("$scale_exe" get | sed -n 's/^current=\([0-9]*\).*/\1/p')
echo "start scale: $orig" | tee -a "$out/matrix.log"
restore() { "$scale_exe" set "$orig" >> "$out/matrix.log" 2>&1; echo "restored: $("$scale_exe" get)" | tee -a "$out/matrix.log"; }
trap restore EXIT
trap 'exit 130' INT TERM
robots=(unaware system per_monitor per_monitor_v2)
run() { "$rscript" "$here/probe_run.R" --out "$(cygpath -m "$out")" --templates "$(cygpath -m "$tpl")" "$@" 2>&1 | tee -a "$out/matrix.log" | tail -1; }
for s in "${scales[@]}"; do
  [ "${LIVE_ONLY:-0}" = 1 ] && break
  "$scale_exe" set "$s" | tee -a "$out/matrix.log" || exit 3
  sleep 3
  for r in "${robots[@]}"; do run --robot "$r" --scale "$s" --phase fresh; done
done
for s in "${scales[@]}"; do
  [ "$s" = "$orig" ] && continue
  "$scale_exe" set "$orig" | tee -a "$out/matrix.log" || exit 3
  sleep 3
  for t in unaware system pmv2; do
    "$here/build/dpi-probe-$t.exe" --log "$(cygpath -w "$out/probe-$t.jsonl")" --x 40 --y 40 &
  done
  sleep 3
  "$scale_exe" set "$s" | tee -a "$out/matrix.log" || exit 3
  sleep 3
  for r in "${robots[@]}"; do run --robot "$r" --scale "$s" --phase live; done
  run --robot per_monitor_v2 --scale "$s" --phase stop
done
