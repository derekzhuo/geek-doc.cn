#!/usr/bin/env bash
# 完整流水线：构建三种仿真模型 → 功能等价/阴性对照 → 恢复复跑 → 5 轮性能基准 → 汇总
set -euo pipefail
cd "$(dirname "$0")"

HALF="${HALF:-2000000}"
ROUNDS="${ROUNDS:-5}"

mkdir -p results
echo "== [1/5] build (verilator $(verilator --version | awk '{print $2}')) =="
make all

echo "== [2/5] functional runs (half_cycles=$HALF) =="
obj_dir/dupe/Vtop_dupe "$HALF" results/func_dupe normal
obj_dir/shared/Vtop_shared "$HALF" results/func_shared
obj_dir/dupe/Vtop_dupe "$HALF" results/func_dupe_phase phase
obj_dir/dupe_enmm/Vtop_dupe "$HALF" results/func_dupe_enmm normal

echo "== [3/5] recovery rerun (must be byte-identical to func_dupe) =="
obj_dir/dupe/Vtop_dupe "$HALF" results/recover_dupe normal

echo "== [4/5] validate equivalence and negative-control signatures =="
if command -v node >/dev/null 2>&1; then
  node tools/validate.mjs
else
  echo "node unavailable in this environment; run tools/docker-functional.sh on the host"
fi

echo "== [5/5] benchmark $ROUNDS independent rounds per mode =="
bash tools/bench.sh "$ROUNDS" "$HALF"
if command -v node >/dev/null 2>&1; then
  node tools/summarize.mjs
else
  echo "node unavailable in this environment; run tools/docker-bench.sh on the host"
fi

echo "ALL DONE"
