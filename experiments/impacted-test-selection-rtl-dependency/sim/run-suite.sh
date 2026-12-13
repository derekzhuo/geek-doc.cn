#!/usr/bin/env bash
# 用法: run-suite.sh <manifest> <testbench...>
# 串行跑给定 testbench，统计执行数、通过数与总耗时（毫秒）。
set -euo pipefail
cd "$(dirname "$0")/.."

manifest=$1; shift
repeat=${RUN_REPEAT:-1}
tests=("$@")
start=$(date +%s%N)
pass=0
for tb in "${tests[@]}"; do
  for ((i=1; i<=repeat; i++)); do
    if sim/run-test.sh "$manifest" "$tb" >/dev/null; then
      pass=$((pass+1))
    else
      echo "SUITE: $tb round $i FAILED" >&2
    fi
  done
done
elapsed_ms=$(( ($(date +%s%N) - start) / 1000000 ))
total=$(( ${#tests[@]} * repeat ))
echo "SUITE SUMMARY: tests_selected=${#tests[@]} runs=$total pass=$pass elapsed_ms=$elapsed_ms repeat=$repeat"
[ "$pass" -eq "$total" ]
