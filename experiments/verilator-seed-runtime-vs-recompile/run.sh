#!/usr/bin/env bash
# RUNTIME：一次构建 + 运行期 plusarg 传种子；RECOMPILE：每个种子完整重编译。
# 编译与运行分别用 tools/time-wrap.py 计量（wall/user/sys/RSS），TSV 逐行落盘，原始输出保存在 results/raw/。
set -euo pipefail
cd "$(dirname "$0")"

SEEDS=(1 2 3 5 8 13 21 34)
ROUNDS=${ROUNDS:-3}
TXNS=${TXNS:-1000000}
STAMP=$(date -u +%Y%m%d-%H%M%S)
OUT=results/run-$STAMP
mkdir -p "$OUT/raw"
TSV=$OUT/measurements.tsv
echo -e "mode\tphase\tseed\tround\twall_s\tuser_s\tsys_s\tmaxrss_kb\tchecksum\tsource" > "$TSV"

to_seconds() {
  local t=$1
  if [[ $t == *:* ]]; then
    local m=${t%%:*}
    local s=${t##*:}
    awk -v m="$m" -v s="$s" 'BEGIN { printf "%.2f", m * 60 + s }'
  else
    printf '%s' "$t"
  fi
}

measure() {
  local mode=$1 phase=$2 seed=$3 round=$4 log=$5; shift 5
  python3 tools/time-wrap.py "$@" > "$log" 2>&1
  local wall_raw wall user sys rss cksum src
  wall_raw=$(grep "Elapsed (wall) clock time" "$log" | sed 's/.*): //')
  wall=$(to_seconds "$wall_raw")
  user=$(grep "User time (seconds):" "$log" | awk '{print $NF}')
  sys=$(grep "System time (seconds):" "$log" | awk '{print $NF}')
  rss=$(grep "Maximum resident set size" "$log" | awk '{print $NF}')
  cksum=$(grep -o "checksum=0x[0-9a-f]\+" "$log" | head -1 | cut -d= -f2 || true)
  src=$(sed -n 's/.*source= *\([a-z]*\).*/\1/p' "$log" | head -1 || true)
  echo -e "$mode\t$phase\t$seed\t$round\t$wall\t$user\t$sys\t$rss\t$cksum\t$src" >> "$TSV"
}

# RUNTIME：只构建一次（默认 SEED=1），编译计量三轮取稳定值
for r in $(seq 1 "$ROUNDS"); do
  rm -rf obj/seed-1
  measure RUNTIME compile 1 "$r" "$OUT/raw/runtime-compile-r$r.log" make build SEED=1
done
for s in "${SEEDS[@]}"; do
  for r in $(seq 1 "$ROUNDS"); do
    measure RUNTIME run "$s" "$r" "$OUT/raw/runtime-run-s$s-r$r.log" \
      ./obj/seed-1/seed_demo +SEED="$s" +TXNS="$TXNS"
  done
done

# RECOMPILE：每个种子全新目录完整编译，再用烘焙进二进制的宏种子运行
for s in "${SEEDS[@]}"; do
  rm -rf "obj/seed-$s"
  measure RECOMPILE compile "$s" 1 "$OUT/raw/recompile-compile-s$s.log" make build SEED="$s"
  for r in $(seq 1 "$ROUNDS"); do
    measure RECOMPILE run "$s" "$r" "$OUT/raw/recompile-run-s$s-r$r.log" \
      "./obj/seed-$s/seed_demo" +TXNS="$TXNS"
  done
done

ln -sfn "run-$STAMP" results/latest
echo "wrote $TSV"
head -6 "$TSV"
