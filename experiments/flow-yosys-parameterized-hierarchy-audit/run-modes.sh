#!/usr/bin/env bash
# 对比三种 top 处理方式：不指定 top、显式正确 top、显式错误 top
set -uo pipefail
exec 2>&1

echo "===== 模式 1：hierarchy 不带 -top，不裁剪未用模块 ====="
yosys -p "read_verilog delay_reg.v top.v orphan.v; hierarchy; select -list"
echo

echo "===== 模式 2：hierarchy -top top，孤儿模块与通用模板被移除 ====="
yosys -p "read_verilog delay_reg.v top.v orphan.v; hierarchy -top top; select -list"
echo

echo "===== 模式 3：hierarchy -top 指向不存在的模块 ====="
yosys -p "read_verilog delay_reg.v top.v orphan.v; hierarchy -top nonexistent_top"
echo "wrong-top yosys exit code: $?"
