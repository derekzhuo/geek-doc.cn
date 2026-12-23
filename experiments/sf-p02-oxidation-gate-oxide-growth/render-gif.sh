#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HTML="${1:-$SCRIPT_DIR/oxidation.html}"
OUT="${2:-$SCRIPT_DIR/oxidation.gif}"
DUR="${3:-10.0}"
FPS="${4:-12.5}"
WIDTH="${5:-900}"
COLORS="${6:-160}"
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"

for cmd in python3 magick; do
  command -v "$cmd" >/dev/null 2>&1 || { printf 'missing command: %s\n' "$cmd" >&2; exit 1; }
done
[ -x "$CHROME" ] || { printf 'Chrome not found; set CHROME to the browser executable.\n' >&2; exit 1; }

N=$(python3 -c 'import sys; print(int(round(float(sys.argv[1]) * float(sys.argv[2]))))' "$DUR" "$FPS")
[ "$N" -gt 0 ] || { printf 'frame count must be positive\n' >&2; exit 1; }
HTML_URL=$(python3 -c 'import pathlib,sys; print(pathlib.Path(sys.argv[1]).resolve().as_uri())' "$HTML")
WORK="$OUT.frames.$$"
mkdir "$WORK"
cleanup() {
  if [ -d "$WORK" ]; then
    rm -rf -- "$WORK"
  fi
}
trap cleanup EXIT INT TERM

printf 'frames=%s dur=%s fps=%s\n' "$N" "$DUR" "$FPS"
pids=()
for w in 0 1 2 3; do
  (
    for ((n=w; n<N; n+=4)); do
      t=$(python3 -c 'import sys; print(f"{float(sys.argv[1])/float(sys.argv[2]):.4f}")' "$n" "$FPS")
      "$CHROME" --headless=new --disable-gpu --hide-scrollbars \
        --force-device-scale-factor=1 --window-size=1080,608 \
        --user-data-dir="$WORK/prof-$w" --no-first-run --no-default-browser-check \
        --screenshot="$WORK/f_$(printf '%04d' "$n").png" "${HTML_URL}?t=${t}" >/dev/null 2>&1
    done
  ) &
  pids+=("$!")
done
for pid in "${pids[@]}"; do
  wait "$pid"
done

COUNT=$(find "$WORK" -maxdepth 1 -name 'f_*.png' | wc -l | tr -d ' ')
printf 'rendered=%s\n' "$COUNT"
if [ "$COUNT" -ne "$N" ]; then
  printf 'frame count mismatch: %s != %s\n' "$COUNT" "$N" >&2
  exit 1
fi

DELAY=$(python3 -c 'import sys; print(max(2, round(100.0 / float(sys.argv[1]))))' "$FPS")
magick -delay "$DELAY" -loop 0 "$WORK"/f_*.png -resize "${WIDTH}x" \
  -strip -layers Optimize -colors "$COLORS" -dither None "$OUT"
printf 'gif=%s\n' "$(basename "$OUT")"
ls -lh "$OUT"
