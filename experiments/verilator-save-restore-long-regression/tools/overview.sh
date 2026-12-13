#!/usr/bin/env bash
# 证据总览：把五轮基准中位数、K 任务盈亏扫描、功能断言、外部状态失败边界
# 四段真实结果拼到一屏，便于一次核对。全部输出来自 results/ 既有日志，不重新计算。
set -euo pipefail
cd "$(dirname "$0")/.."

clear
echo "===== [1] five-round benchmark medians ====="
sed -n '2,11p' results/bench.log

echo
echo "===== [2] K-task break-even sweep (real process wall time) ====="
cat results/sweep.log

echo
echo "===== [3] functional assertions ====="
grep '^PASS' results/functional.log

echo
echo "===== [4] external-state failure boundaries ====="
echo "--- naive recovery (expect SIGSEGV) ---"
cat results/failure/naive-crash.log
echo "--- truncated external file ---"
cat results/failure/truncate.log
echo "--- moved external file ---"
cat results/failure/moved.log
