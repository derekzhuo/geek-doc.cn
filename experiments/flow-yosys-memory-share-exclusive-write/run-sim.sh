#!/usr/bin/env bash
# 三向穷举仿真（互斥写）+ 冲突写优先级仿真
set -euo pipefail

bash gen-netlists.sh

echo
echo "===== iverilog 三向穷举：RTL vs 无 share 网表 vs share 网表 ====="
iverilog -g2012 -o sim_excl.vvp \
    /usr/share/yosys/simlib.v \
    mem_excl.v netlist_excl_noshare.v netlist_excl_share.v tb_excl.v
vvp sim_excl.vvp

echo
echo "===== iverilog 冲突写：RTL vs share 网表，含同周期双写优先级 ====="
iverilog -g2012 -o sim_conflict.vvp \
    /usr/share/yosys/simlib.v \
    mem_conflict.v netlist_conflict_share.v tb_conflict.v
vvp sim_conflict.vvp
