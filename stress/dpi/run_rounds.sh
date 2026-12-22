#!/usr/bin/env bash
# E1: the 9-round CardioSys runs of six builds at each display scale. The files each run writes
# to its build's out/ folder, and the summary, are copied to <out-dir>/<scale>/. While a build runs, the DPI awareness of the
# process that owns its CardioSys window is read with dpiof.exe. The display goes back to the
# scale it had at the start however the script ends.
#   stress/dpi/run_rounds.sh <out-dir> [scales...]
set -u
here="$(cd "$(dirname "$0")" && pwd)"
stress="$(dirname "$here")"
mkdir -p "$1"; out="$(cd "$1" && pwd)"; shift
[ $# -gt 0 ] && scales=("$@") || scales=(100 125 150 175)
rscript="${RSCRIPT:-/c/Program Files/R/R-4.5.2/bin/Rscript.exe}"
scale_exe="$here/build/dpiscale.exe"
orig=$("$scale_exe" get | sed -n 's/^current=\([0-9]*\).*/\1/p')
echo "start scale: $orig" | tee -a "$out/rounds.log"
# The winrpa the runs load: the first library on R_LIBS that has it, else the user library.
echo "winrpa: $("$rscript" -e 'cat(find.package("winrpa"), packageDescription("winrpa")$Built)')" | tee -a "$out/rounds.log"
restore() { "$scale_exe" set "$orig" >> "$out/rounds.log" 2>&1; echo "restored: $("$scale_exe" get)" | tee -a "$out/rounds.log"; }
trap restore EXIT
trap 'exit 130' INT TERM
uia="--direct --fast --chaos 0.2 --seed 11"
builds=("win32 9 $uia" "win32-50k-x86 9 $uia" "wpf 9 $uia" "qt 9 $uia" "electron 9 $uia"
        "dearpygui 9 --fast --chaos 0.3 --seed 21 --answer-no-once")
# ONLY="wpf dearpygui" runs just those builds; ROUNDS=1 runs one round instead of nine.
if [ -n "${ONLY:-}" ]; then
  keep=(); for b in "${builds[@]}"; do [[ " $ONLY " == *" ${b%% *} "* ]] && keep+=("$b"); done
  builds=("${keep[@]}")
fi
[ -n "${ROUNDS:-}" ] && builds=("${builds[@]/ 9 / $ROUNDS }")
watch_awareness() {  # $1 = file to append "<pid> <awareness> <title>" lines to
  while :; do
    powershell.exe -NoProfile -Command \
      'Get-Process | Where-Object { $_.MainWindowTitle -like "CardioSys*" } | ForEach-Object { "$($_.Id)`t$($_.MainWindowTitle)" }' 2>/dev/null |
      tr -d '\r' | while IFS=$'\t' read -r pid title; do
        [ -n "$pid" ] && echo "$("$here/build/dpiof.exe" "$pid") $title" >> "$1"
      done
    sleep 10
  done
}
for s in "${scales[@]}"; do
  "$scale_exe" set "$s" | tee -a "$out/rounds.log" || exit 3
  sleep 3
  mkdir -p "$out/$s"
  for b in "${builds[@]}"; do
    app="${b%% *}"
    echo "== $s% $b" | tee -a "$out/rounds.log"
    stamp="$out/$s/.$app.start"; : > "$stamp"
    watch_awareness "$out/$s/$app.awareness" & w=$!
    (cd "$stress/.." && "$rscript" stress/run_stress.R $b) > "$out/$s/$app.txt" 2>&1
    kill "$w" 2>/dev/null; wait "$w" 2>/dev/null
    grep -A3 '^== summary' "$out/$s/$app.txt" | tail -2 | tee -a "$out/rounds.log"
    # Copy only the files this run wrote: the build's out/ folder keeps every earlier run's
    # evidence too, and copying all of it each time filled the disk.
    rm -rf "$out/$s/$app"; mkdir -p "$out/$s/$app"
    (cd "$stress/out/$app" && find . -type f -newer "$stamp" -exec cp --parents -t "$out/$s/$app" {} +)
    # The screenshots are now in <out-dir>; drop them from out/ so it does not grow run after run.
    find "$stress/out/$app" -type f -name '*.bmp' -newer "$stamp" -delete
    rm -f "$stamp"
  done
done
