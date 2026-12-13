#!/usr/bin/env bash
# 证据总览：只摘录 results/ 既有日志，把四组墙钟中位数、单任务分布、
# 上下文切换/迁移对比拼到一屏，不重新计算、不重跑实验。
set -euo pipefail
cd "$(dirname "$0")/.."

clear 2>/dev/null || true
for mode in free pinned overlap extreme; do
    echo "===== $mode ====="
    cat "results/$mode/summary.txt"
    echo
done
echo "===== per-round wall time (ms) ====="
for mode in free pinned overlap extreme; do
    printf '%-9s ' "$mode"
    awk 'NR>1 {printf "%s ", $2}' "results/$mode/wall.tsv"
    echo
done
