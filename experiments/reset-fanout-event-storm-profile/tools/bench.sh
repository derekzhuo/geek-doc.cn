#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

ROUNDS="${1:-5}"
LONG_RESET="${LONG_RESET:-1024}"
SHORT_RESET="${SHORT_RESET:-64}"
INIT_RESET="${INIT_RESET:-1}"
STEADY_CYCLES="${STEADY_CYCLES:-10000}"
OUT=results/bench.tsv
mkdir -p results

echo -e "mode\treset_cycles\tsteady_cycles\teval_count\treset_wall_ms\tsteady_wall_ms\ttotal_wall_ms\treset_per_cycle_us\tsteady_per_cycle_us\tchecksum\tupdate_count\tmax_rss_kb" > "$OUT"

run_one() {
  local mode="$1" reset_cycles="$2" round="$3"
  local prefix="results/bench_${mode}_r${round}"
  local log="${prefix}.log"
  obj_dir/Vtop "$mode" "$reset_cycles" "$STEADY_CYCLES" "$prefix" | tee "$log"
  tail -n +2 "${prefix}.summary.tsv" >> "$OUT"
}

for r in $(seq 1 "$ROUNDS"); do
  run_one long "$LONG_RESET" "$r"
  run_one short "$SHORT_RESET" "$r"
  run_one init "$INIT_RESET" "$r"
done

echo "bench.tsv written ($ROUNDS rounds x 3 modes)"
