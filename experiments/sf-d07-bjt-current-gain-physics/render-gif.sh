#!/bin/zsh
# 将确定性帧驱动的单文件 HTML 动画导出为慢速讲解 GIF（12 s / 6 fps / 900 px）
# 用法: ./render-gif.sh <html绝对路径> <输出gif路径> [时长秒=12] [fps=6] [宽度=900] [颜色数=64]
set -e
HTML="${1:-$PWD/bjt-current-gain-physics.html}"
OUT="${2:-$PWD/bjt-current-gain-physics.gif}"
DUR="${3:-12}"
FPS="${4:-6}"
WIDTH="${5:-900}"
COLORS="${6:-64}"
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
BASE="file://${HTML}?t="
TMP="$(mktemp -d /tmp/bjt-anim-frames.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
N=$(python3 -c "print(int(round(float('$DUR') * float('$FPS'))))")
echo "frames=$N dur=$DUR fps=$FPS tmp=$TMP"
for w in 0 1; do
  (
    for (( n=w; n<N; n+=2 )); do
      t=$(python3 -c "print(f'{float('$n')/float('$FPS'):.4f}')")
      shot="$TMP/f_$(printf '%04d' $n).png"
      for attempt in 1 2 3; do
        profile="$TMP/prof-$w"
        if [ "$attempt" -gt 1 ]; then profile="$TMP/retry-$w-$n-$attempt"; fi
        if "$CHROME" --headless=new --disable-gpu --hide-scrollbars \
          --force-device-scale-factor=1 --window-size=1080,608 \
          --user-data-dir="$profile" --no-first-run --no-default-browser-check \
          --screenshot="$shot" "${BASE}${t}" >/dev/null 2>&1; then
          if [ -s "$shot" ]; then break; fi
        fi
        rm -f "$shot"
        if [ "$attempt" -eq 3 ]; then
          echo "frame render failed: $n" >&2
          exit 1
        fi
        sleep 1
      done
    done
  ) &
done
wait
COUNT=$(find "$TMP" -maxdepth 1 -name 'f_*.png' | wc -l | tr -d ' ')
echo "rendered=$COUNT"
if [ "$COUNT" -ne "$N" ]; then echo "frame count mismatch: $COUNT != $N" >&2; exit 1; fi
DELAY=$(python3 -c "print(max(2, round(100.0 / float('$FPS'))))")
magick -delay "$DELAY" -loop 0 "$TMP"/f_*.png -resize "${WIDTH}x" \
  -strip -layers Optimize -colors "$COLORS" -dither None "$OUT"
echo "gif=$OUT"
ls -lh "$OUT"
