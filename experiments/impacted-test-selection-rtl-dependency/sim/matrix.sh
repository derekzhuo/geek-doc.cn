#!/usr/bin/env bash
# 全场景矩阵：基线审计、叶子模块改动、共享 package 改动、构建脚本改动、
# 漏边阴性对照（含无审计时的漏选演示与审计触发的全量回退）。
# 产物：results/ 下逐场景日志 + summary.tsv。
set -euo pipefail
cd "$(dirname "$0")/.."

GOOD=sim/deps.tsv
BROKEN=sim/deps-broken.tsv
export RUN_REPEAT=${RUN_REPEAT:-5}
mkdir -p results build

snapshot=$(mktemp -d)
cp rtl/crc.sv rtl/types_pkg.sv sim/iverilog-flags.cfg "$snapshot"/
restore() {
  cp "$snapshot"/crc.sv rtl/crc.sv
  cp "$snapshot"/types_pkg.sv rtl/types_pkg.sv
  cp "$snapshot"/iverilog-flags.cfg sim/iverilog-flags.cfg
}
trap 'restore; rm -rf "$snapshot"' EXIT

run_scenario() {
  local name=$1 manifest=$2; shift 2
  local sel_log=results/select-${name}.log
  mapfile -t picked < <(sim/select-tests.sh "$manifest" -- "$@" 2>"$sel_log")
  echo "[$name] changed: $*" | tee -a results/summary.tsv
  cat "$sel_log"
  echo "[$name] selected: ${picked[*]} (${#picked[@]}/4)"
  sim/run-suite.sh "$manifest" "${picked[@]}" 2>&1 | tee results/suite-${name}.log \
    | grep 'SUITE SUMMARY' | tee -a results/summary.tsv
  restore
}

: > results/summary.tsv

echo "=== 0. 基线：正确清单审计 ==="
sim/audit-manifest.sh "$GOOD" | tee results/audit-good.log

echo "=== 1. 叶子模块改动 rtl/crc.sv ==="
cp rtl/variants/crc-leaf.sv rtl/crc.sv
run_scenario leaf "$GOOD" rtl/crc.sv

echo "=== 2. 共享 package 改动 rtl/types_pkg.sv ==="
cp rtl/variants/types_pkg-add-op.sv rtl/types_pkg.sv
run_scenario package "$GOOD" rtl/types_pkg.sv

echo "=== 3. 构建脚本改动 sim/iverilog-flags.cfg ==="
cp sim/variants/iverilog-flags-wall.cfg sim/iverilog-flags.cfg
run_scenario build-script "$GOOD" sim/iverilog-flags.cfg

echo "=== 4. 阴性对照：漏边清单 + package 改动 ==="
cp rtl/variants/types_pkg-add-op.sv rtl/types_pkg.sv
echo "--- 4a. 关闭审计：漏边清单会漏掉 tb_top ---"
mapfile -t blind < <(sim/select-tests.sh "$BROKEN" --no-audit -- rtl/types_pkg.sv 2>results/select-negative-blind.log)
cat results/select-negative-blind.log
echo "[negative-blind] selected: ${blind[*]} (${#blind[@]}/4, 期望漏 tb_top)"
echo "NEGATIVE BLIND: ${blind[*]}" | tee -a results/summary.tsv

echo "--- 4b. 开启审计：审计失败 -> FALLBACK-FULL ---"
mapfile -t safe < <(sim/select-tests.sh "$BROKEN" -- rtl/types_pkg.sv 2>results/select-negative-fallback.log)
cat results/select-negative-fallback.log
echo "[negative-fallback] selected: ${safe[*]} (${#safe[@]}/4, 期望全量 4 个)"
echo "NEGATIVE FALLBACK: ${safe[*]}" | tee -a results/summary.tsv
# 回退后按正常构建清单实际执行选中的全量集合，直接验证回退路径可跑通
sim/run-suite.sh "$GOOD" "${safe[@]}" 2>&1 | tee results/suite-negative-fallback.log \
  | grep 'SUITE SUMMARY' | tee -a results/summary.tsv
restore

echo
echo "=== 全量回归参照（4 个 testbench 全跑）==="
sim/run-suite.sh "$GOOD" tb_alu tb_crc tb_fifo tb_top 2>&1 | tee results/suite-full.log \
  | grep 'SUITE SUMMARY' | tee -a results/summary.tsv

echo "=== matrix 完成，汇总见 results/summary.tsv ==="
