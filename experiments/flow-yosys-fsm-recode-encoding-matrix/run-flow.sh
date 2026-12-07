#!/usr/bin/env bash
# 对同一只六状态 Moore FSM 跑 fsm_detect/extract/recode 编码矩阵
# 产出：每档编码的 encfile 映射、人类可读 stat 表、可仿真门级网表，以及手工 one-hot 识别边界日志
set -euo pipefail
cd "$(dirname "$0")"
exec 2>&1

# $1 = recode 令牌（binary / one-hot），$2 = 文件标签（binary / onehot）
run_encoded () {
    local token="$1" tag="$2"
    echo "================ encoding token=${token} (${tag}) ================"
    yosys -p "
        read_verilog fsm_moore.v
        proc
        fsm_detect
        fsm_extract
        fsm_recode -encoding ${token} -encfile map_${tag}.enc
        fsm_expand
        opt -full
        stat
        flatten
        rename fsm_moore gate_dut
        write_verilog -norename netlist_gate_${tag}.v
    "
    echo "---- encfile ${tag} ----"
    cat "map_${tag}.enc"
}

echo "########## A. 无属性 FSM：binary / one-hot 两档 -encoding ##########"
run_encoded binary binary
run_encoded one-hot onehot

echo "########## B. 显式 fsm_encoding=one-hot 属性（属性优先，-encoding binary 不应覆盖） ##########"
yosys -p "
    read_verilog fsm_moore_attr_onehot.v
    proc
    fsm_detect
    fsm_extract
    fsm_recode -encoding binary -encfile map_attr.enc
    fsm_expand
    opt -full
    stat
    flatten
    rename fsm_moore_attr_onehot gate_dut
    write_verilog -norename netlist_gate_attr.v
"
echo "---- encfile attr（命令请求 binary，属性 one-hot 应胜出）----"
cat map_attr.enc

echo "########## C. 手工 one-hot 边界：fsm_detect/extract 应找不到编码 FSM ##########"
yosys -p "
    read_verilog fsm_manual_onehot.v
    proc
    fsm_detect
    fsm_extract
    stat
" || true
echo "（若上面没有 \$fsm 单元格、fsm_extract 无 Extracting FSM 记录，即说明手工 one-hot 不被识别）"
