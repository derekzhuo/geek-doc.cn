#!/usr/bin/env bash
# proc 缺失对照：FSM pass 与 opt pass 在「进程未降级」时各自的真实反应
set -euo pipefail
cd "$(dirname "$0")"
exec 2>&1

echo "########## 场景 1：read_verilog 后不跑 proc，直接 fsm_detect/fsm_extract ##########"
yosys -p "read_verilog fsm_moore.v; fsm_detect; fsm_extract" 2>&1 | \
    grep -E "FSM_DETECT|FSM_EXTRACT|Found FSM|Extracting FSM|process|Warning|Ignoring" || \
    echo ">>> 两个 FSM pass 只打印标题，零 Found/Extracting（静默空转），无 contains processes 告警"

echo
echo "########## 场景 2：read_verilog 后不跑 proc，直接 opt ##########"
yosys -p "read_verilog fsm_moore.v; opt" 2>&1 | \
    grep -E "contains processes|Ignoring module|Warnings:"
