#!/bin/zsh
# 把确定性帧驱动的 HTML 动画导出为循环 GIF
# 用法: ./render-gif.sh <html绝对路径> <输出gif路径> [时长秒=10.0] [fps=12.5] [宽度=900] [颜色数=160]
set -e
HTML="${1:-$PWD/intrinsic.html}"
OUT="${2:-$PWD/intrinsic.gif}"
DUR="${3:-10.0}"
FPS="${4:-12.5}"
WIDTH="${5:-900}"
COLORS="${6:-160}"
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
BASE="file://${HTML}?t="
TMP="$(mktemp -d /tmp/anim-frames.XXXXXX)"
N=$(python3 -c "print(int(round(float('$DUR') * float('$FPS'))))")
echo "frames=$N dur=$DUR fps=$FPS tmp=$TMP"
WORKERS="${WORKERS:-2}"
for (( w=0; w<WORKERS; w++ )); do
  (
    for (( n=w; n<N; n+=WORKERS )); do
      t=$(python3 -c "print(f'{float('$n')/float('$FPS'):.4f}')")
      out="$TMP/f_$(printf '%04d' $n).png"
      for attempt in 1 2 3; do
        profile="$TMP/prof-$w-$n-$attempt"
        if "$CHROME" --headless=new --disable-gpu --hide-scrollbars \
          --force-device-scale-factor=1 --window-size=1080,608 \
          --user-data-dir="$profile" --no-first-run --no-default-browser-check \
          --screenshot="$out" "${BASE}${t}" >/dev/null 2>&1; then
          if [ -s "$out" ]; then
            rm -rf "$profile"
            break
          fi
        fi
        rm -rf "$profile"
      done
      if [ ! -s "$out" ]; then echo "frame failed: n=$n" >&2; exit 1; fi
    done
  ) &
done
wait
COUNT=$(ls "$TMP"/f_*.png | wc -l | tr -d ' ')
echo "rendered=$COUNT"
if [ "$COUNT" -ne "$N" ]; then echo "frame count mismatch: $COUNT != $N" >&2; exit 1; fi
DELAY=$(python3 -c "print(max(2, round(100.0 / float('$FPS'))))")
magick -delay "$DELAY" -loop 0 "$TMP"/f_*.png -resize "${WIDTH}x" \
  -strip -layers Optimize -colors "$COLORS" -dither None "$OUT"
echo "gif=$OUT"
ls -lh "$OUT"
rm -rf "$TMP"
