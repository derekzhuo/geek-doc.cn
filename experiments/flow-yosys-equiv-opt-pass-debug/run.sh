#!/usr/bin/env bash
# 在 geek-eda:0.4-flow 容器内执行：两档优化等价证明 + 仿真反例
# 故意错误的 techmap 映射单独用 fail_wrong_map.ys 跑（预期非零退出）
set -u

echo "## $(yosys -V)"
echo "## $(iverilog -V 2>/dev/null | head -1)"
echo "## case1: equiv_opt -assert opt"
yosys -s pass_opt.ys
echo "pass_opt exit code: $?"

echo "## case2: equiv_opt -assert opt -full"
yosys -s pass_opt_full.ys
echo "pass_opt_full exit code: $?"

echo "## case3: iverilog 反例（加法 vs 减法，同一激励）"
iverilog -o cex_tb.vvp cex_tb.v && vvp cex_tb.vvp
echo "cex exit code: $?"
