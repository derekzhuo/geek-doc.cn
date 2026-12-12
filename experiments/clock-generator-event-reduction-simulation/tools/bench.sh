#!/usr/bin/env bash
# 每种结构独立进程跑 ROUNDS 轮，逐轮把 METRICS 行规整成 TSV。
set -euo pipefail
cd "$(dirname "$0")/.."

ROUNDS="${1:-5}"
HALF="${2:-2000000}"
OUT=results/bench.tsv
mkdir -p results

echo -e "mode\tround\thalf_cycles\teval_count\tclk_toggles\twall_ms\tmax_rss_kb" > "$OUT"

run_one() {
  local bin="$1" mode="$2" round="$3" extra="$4"
  local log="results/bench_${mode}_r${round}.log"
  "$bin" "$HALF" "results/bench_${mode}_r${round}" $extra | tee "$log"
  local line
  line=$(grep '^METRICS' "$log")
  # shellcheck disable=SC2086
  set -- $line
  local hc ev ct wm rss
  hc=$(echo "$line"  | sed -n 's/.*half_cycles=\([0-9]*\).*/\1/p')
  ev=$(echo "$line"  | sed -n 's/.*eval_count=\([0-9]*\).*/\1/p')
  ct=$(echo "$line"  | sed -n 's/.*clk_toggles=\([0-9]*\).*/\1/p')
  wm=$(echo "$line"  | sed -n 's/.*wall_ms=\([0-9.]*\).*/\1/p')
  rss=$(echo "$line" | sed -n 's/.*max_rss_kb=\([0-9]*\).*/\1/p')
  echo -e "${mode}\t${round}\t${hc}\t${ev}\t${ct}\t${wm}\t${rss}" >> "$OUT"
}

for r in $(seq 1 "$ROUNDS"); do
  run_one obj_dir/dupe/Vtop_dupe   dupe   "$r" "normal"
  run_one obj_dir/shared/Vtop_shared shared "$r" ""
done

echo "bench.tsv written ($ROUNDS rounds x 2 modes)"
