#!/usr/bin/env bash
# 容器内全流程：静态证据 → 构建 → 功能对账 → 不收敛实证 → gprof → 基准 → 环深扫描。
set -euo pipefail
cd "$(dirname "$0")"

mkdir -p results
echo "== [1/7] build all models (verilator $(verilator --version | awk '{print $2}')) =="
make all

echo "== [2/7] lint / stats / 生成代码静态证据（依赖上一步 obj_dir） =="
bash tools/lint-static.sh 2>&1 | tee results/static-evidence.log

echo "== [3/7] functional equivalence + negative controls =="
bash tools/functional.sh 2>&1 | tee results/functional.log

echo "== [4/7] oscillator ring non-convergence runtime evidence =="
bash tools/osc-fatal.sh

echo "== [5/7] gprof profile (convergence pass counts) =="
make prof
mkdir -p results/prof
bash tools/profile.sh 2>&1 | tee results/prof/profile-summary.log
bash tools/prof-sweep.sh 2>&1 | tee results/prof/pass-count-sweep.log

echo "== [6/7] 5-round benchmark =="
bash tools/bench.sh "${ROUNDS:-5}" "${CYCLES:-1000000}"

echo "== [7/7] ring-depth sweep =="
bash tools/sweep.sh

if command -v node >/dev/null 2>&1; then
  node tools/summarize.mjs
else
  echo "node unavailable; run tools/docker-bench.sh on the host to summarize"
fi
echo "ALL DONE"
