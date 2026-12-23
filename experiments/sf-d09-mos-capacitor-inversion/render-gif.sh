#!/bin/zsh
# 将确定性帧驱动的单文件 HTML 动画导出为 GIF
# 用法: ./render-gif.sh [html路径] [输出gif路径] [时长秒=12.0] [fps=12.5] [宽度=900] [颜色数=160]
set -e

HTML="${1:-$PWD/mos-capacitor.html}"
OUT="${2:-$PWD/mos-capacitor.gif}"
DUR="${3:-12.0}"
FPS="${4:-12.5}"
WIDTH="${5:-900}"
COLORS="${6:-160}"
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"

case "$HTML" in
  /*) ;;
  *) HTML="$PWD/$HTML" ;;
esac
case "$OUT" in
  /*) ;;
  *) OUT="$PWD/$OUT" ;;
esac

BASE="file://${HTML}?t="
TMP="$(mktemp -d -t mos-cap-frames)"
trap 'rm -rf "$TMP"' EXIT
N=$(python3 -c "import sys; print(int(round(float(sys.argv[1]) * float(sys.argv[2]))))" "$DUR" "$FPS")
echo "frames=$N dur=$DUR fps=$FPS"

FAIL_MARKER="$TMP/failed"
for w in 0 1 2 3; do
  (
    for (( n=w; n<N; n+=4 )); do
      t=$(python3 -c "import sys; print(f'{int(sys.argv[1]) / float(sys.argv[2]):.4f}')" "$n" "$FPS")
      shot="$TMP/f_$(printf '%04d' "$n").png"
      for attempt in 1 2 3; do
        profile="$TMP/prof-$w"
        if [ "$attempt" -gt 1 ]; then profile="$TMP/retry-$w-$n-$attempt"; fi
        if "$CHROME" --headless=new --disable-gpu --hide-scrollbars \
          --force-device-scale-factor=1 --window-size=1080,608 \
          --user-data-dir="$profile" --no-first-run --no-default-browser-check \
          --run-all-compositor-stages-before-draw --virtual-time-budget=800 \
          --screenshot="$shot" "${BASE}${t}" >/dev/null 2>&1; then
          if [ -s "$shot" ]; then break; fi
        fi
        rm -f "$shot"
        if [ "$attempt" -eq 3 ]; then
          echo "frame render failed: $n" >&2
          : > "$FAIL_MARKER"
          exit 1
        fi
        sleep 1
      done
    done
  ) &
done
wait

if [ -f "$FAIL_MARKER" ]; then
  echo "one or more frame workers failed" >&2
  exit 1
fi

COUNT=$(find "$TMP" -maxdepth 1 -name 'f_*.png' | wc -l | tr -d ' ')
echo "rendered=$COUNT"
if [ "$COUNT" -ne "$N" ]; then
  echo "frame count mismatch: $COUNT != $N" >&2
  exit 1
fi

DELAY=$(python3 -c "import sys; print(max(2, round(100.0 / float(sys.argv[1]))))" "$FPS")
magick -delay "$DELAY" -loop 0 "$TMP"/f_*.png \
  -resize "${WIDTH}x" -strip -layers Optimize \
  -colors "$COLORS" -dither None "$OUT"

BYTES=$(stat -f%z "$OUT" 2>/dev/null || stat -c%s "$OUT")
echo "gif_bytes=$BYTES"
