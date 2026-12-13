#!/usr/bin/env bash
# 每模式独立进程跑 ROUNDS 轮，METRICS 行规整成 bench.tsv。
set -euo pipefail
cd "$(dirname "$0")/.."
ROUNDS="${1:-5}"
CYCLES="${2:-1000000}"
mkdir -p results/bench
OUT=results/bench.tsv
echo -e "mode\tround\tcycles\teval_count\twall_ms\tns_per_cycle\tmax_rss_kb" > "$OUT"

run_one() {
  local bin="$1" mode="$2" round="$3"
  local log="results/bench/${mode}_r${round}.log"
  if [ "$mode" = "loop" ]; then
    "$bin" "$CYCLES" "results/bench/${mode}_r${round}" "" worst | tee "$log"
  else
    "$bin" "$CYCLES" "results/bench/${mode}_r${round}" worst | tee "$log"
  fi
  local line
  line=$(grep '^METRICS' "$log")
  local cy ev wm ns rss
  cy=$(echo "$line"  | sed -n 's/.*cycles=\([0-9]*\).*/\1/p')
  ev=$(echo "$line"  | sed -n 's/.*eval_count=\([0-9]*\).*/\1/p')
  wm=$(echo "$line"  | sed -n 's/.*wall_ms=\([0-9.]*\).*/\1/p')
  ns=$(echo "$line"  | sed -n 's/.*ns_per_cycle=\([0-9.]*\).*/\1/p')
  rss=$(echo "$line" | sed -n 's/.*max_rss_kb=\([0-9]*\).*/\1/p')
  echo -e "${mode}\t${round}\t${cy}\t${ev}\t${wm}\t${ns}\t${rss}" >> "$OUT"
  # METRICS 已入 bench.tsv、log 保留，逐轮回放 TSV 属可重建大文件，清理
  rm -f "results/bench/${mode}_r${round}.edge.tsv" \
        "results/bench/${mode}_r${round}.window.tsv" \
        "results/bench/${mode}_r${round}.checksum.tsv"
}

for r in $(seq 1 "$ROUNDS"); do
  run_one obj_dir/loop/Vring_loop loop "$r"
  run_one obj_dir/flat/Vring_flat flat "$r"
  run_one obj_dir/cut/Vring_cut   cut  "$r"
done
echo "bench.tsv written ($ROUNDS rounds x 3 modes, $CYCLES cycles each)"
