#!/usr/bin/env bash
# 逐笔（PER）与分块（BATCH）两种 DPI-C 调用粒度的对照扫档。
# 固定交易数，每个配置跑 ROUNDS 轮，/usr/bin/time -v 记录耗时与最大 RSS。
# 用法：./run.sh [交易数，默认 20000003] [轮数，默认 5]
set -euo pipefail

cd "$(dirname "$0")"
make

TXNS=${1:-20000003}
ROUNDS=${2:-5}
SIM=./obj/sim/dpi_batch
OUT=results
mkdir -p "$OUT"

# 块尺寸扫档：1 与逐笔等价；含非 2 的幂 7、常用 256/4096、上限 65536
BLOCKS=(1 4 7 16 64 256 1024 4096 16384 65536)
STAMP=$(date +%Y%m%d-%H%M%S)
RAW="$OUT/raw-$STAMP.log"
TSV="$OUT/summary-$STAMP.tsv"
LATEST="$OUT/latest"
mkdir -p "$LATEST"

echo -e "mode\tblock\tround\twall_s\tuser_s\tsys_s\tmaxrss_kb\tcalls\titems\tchecksum\tmismatches" > "$TSV"

run_one() {
  local mode=$1 block=$2 round=$3 args time_log summary rest
  case $mode in
    PER)   args=(+MODE=PER +TXNS="$TXNS") ;;
    NONE)  args=(+MODE=NONE +TXNS="$TXNS") ;;
    BATCH) args=(+MODE=BATCH +BLOCK="$block" +TXNS="$TXNS") ;;
  esac
  time_log=$(mktemp)
  summary=$(/usr/bin/time -v "$SIM" "${args[@]}" 2>"$time_log")
  echo "$summary" | tee -a "$RAW"
  # shellcheck disable=SC2016
  rest=$(echo "$summary" | sed -n 's/^SUMMARY .*calls=\([0-9]*\) items=\([0-9]*\) checksum=\(0x[0-9a-f]*\) mismatches=\([0-9]*\).*/\1\t\2\t\3\t\4/p')
  wall=$(grep 'Elapsed (wall' "$time_log" | awk -F': ' '{print $2}')
  user=$(grep 'User time' "$time_log" | awk -F': ' '{print $2}')
  sys=$(grep 'System time' "$time_log" | awk -F': ' '{print $2}')
  rss=$(grep 'Maximum resident' "$time_log" | awk -F': ' '{print $2}')
  echo -e "${mode}\t${block}\t${round}\t${wall}\t${user}\t${sys}\t${rss}\t${rest}" >> "$TSV"
  rm -f "$time_log"
}

echo "== NONE floor (no DPI call), ${ROUNDS} rounds ==" | tee "$RAW"
for r in $(seq 1 "$ROUNDS"); do run_one NONE 0 "$r"; done

echo "== PER baseline, ${ROUNDS} rounds ==" | tee -a "$RAW"
for r in $(seq 1 "$ROUNDS"); do run_one PER 0 "$r"; done

for b in "${BLOCKS[@]}"; do
  echo "== BATCH block=$b, ${ROUNDS} rounds ==" | tee -a "$RAW"
  for r in $(seq 1 "$ROUNDS"); do run_one BATCH "$b" "$r"; done
done

cp "$TSV" "$LATEST/summary.tsv"
cp "$RAW" "$LATEST/raw.log"
echo "----"
echo "原始记录：$RAW"
echo "汇总 TSV：$TSV（同时复制到 $LATEST/）"
