#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

LONG_RESET="${LONG_RESET:-1024}"
SHORT_RESET="${SHORT_RESET:-64}"
INIT_RESET="${INIT_RESET:-1}"
STEADY_CYCLES="${STEADY_CYCLES:-10000}"
ROUNDS="${ROUNDS:-5}"

mkdir -p results
echo "== [1/4] build (verilator $(verilator --version | awk '{print $2}')) =="
make all

echo "== [2/4] functional phase runs =="
obj_dir/Vtop long "$LONG_RESET" "$STEADY_CYCLES" results/func_long
obj_dir/Vtop short "$SHORT_RESET" "$STEADY_CYCLES" results/func_short
obj_dir/Vtop init "$INIT_RESET" "$STEADY_CYCLES" results/func_init

echo "== [3/4] validate checksums and phase evidence =="
if command -v node >/dev/null 2>&1; then
  node tools/validate.mjs
else
  echo "node unavailable in this environment; run tools/docker-functional.sh on the host"
fi

echo "== [4/4] benchmark $ROUNDS independent rounds per mode =="
bash tools/bench.sh "$ROUNDS"
if command -v node >/dev/null 2>&1; then
  node tools/summarize.mjs
else
  echo "node unavailable in this environment; run tools/docker-bench.sh on the host"
fi

echo "ALL DONE"
