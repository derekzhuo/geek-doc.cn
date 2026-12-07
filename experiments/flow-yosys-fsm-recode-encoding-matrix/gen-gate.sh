#!/usr/bin/env bash
# 生成完全降级、可被 iverilog+simlib 仿真的门级网表，统一改名 gate_dut
# 三网表唯一差别仍是状态编码：显式 binary / 显式 one-hot / 无属性 auto
set -euo pipefail
cd "$(dirname "$0")"
exec 2>&1

gen () {  # $1 标签 $2 源文件 $3 原顶层
    local tag="$1" src="$2" top="$3"
    echo "================ gen gate_${tag} ================"
    yosys -p "
        read_verilog ${src}
        synth -flatten -top ${top}
        rename ${top} gate_dut
        write_verilog -norename netlist_sim_${tag}.v
    "
}

gen binary fsm_moore_attr_binary.v   fsm_moore_attr_binary
gen onehot fsm_moore_attr_onehot.v   fsm_moore_attr_onehot
gen auto   fsm_moore.v               fsm_moore
