#!/usr/bin/env bash
# 四种写法各跑一次完整 synth -flatten（$fsm 完全降级成 DFF+门），导出 stat JSON 与人类对照表
# 唯一变量是状态编码：显式 binary / 显式 one-hot / 无属性 auto / 手工 one-hot
set -euo pipefail
cd "$(dirname "$0")"
exec 2>&1

emit () {  # $1 标签 $2 设计文件 $3 顶层
    local tag="$1" src="$2" top="$3"
    echo "================ metrics ${tag} ================"
    yosys -p "read_verilog ${src}; synth -flatten -top ${top}; stat" 2>&1 | sed -n '/Printing statistics/,$p'
}

emit binary   fsm_moore_attr_binary.v   fsm_moore_attr_binary
emit onehot   fsm_moore_attr_onehot.v   fsm_moore_attr_onehot
emit auto     fsm_moore.v               fsm_moore
emit manual   fsm_manual_onehot.v       fsm_manual_onehot
