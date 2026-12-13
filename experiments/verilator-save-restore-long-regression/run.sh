#!/usr/bin/env bash
# 容器内全流程：构建 → 功能对账 → 外部状态失败边界 → 五轮基准 → K 任务盈亏扫描。
set -euo pipefail
cd "$(dirname "$0")"

echo "== [1/5] build savable models (verilator $(verilator --version | awk '{print $2}')) =="
make all

echo "== [2/5] functional equivalence (cold vs save/restore) =="
{ printf 'bash tools/functional.sh\n'; bash tools/functional.sh; } 2>&1 | tee results/functional.log

echo "== [3/5] external-state failure boundaries =="
{ printf 'bash tools/failure.sh\n'; bash tools/failure.sh; } 2>&1 | tee results/failure.log

echo "== [4/5] ${ROUNDS:-5}-round benchmark =="
{ printf 'bash tools/bench.sh %s %s %s\n' "${ROUNDS:-5}" "${N:-2000000}" "${M:-1500000}"; bash tools/bench.sh "${ROUNDS:-5}" "${N:-2000000}" "${M:-1500000}"; } 2>&1 | tee results/bench.log

echo "== [5/5] K-task break-even sweep =="
bash tools/sweep-k.sh 2>&1 | tee results/sweep.log

echo "ALL DONE"
