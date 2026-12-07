#!/usr/bin/env bash
# 等价回归：先 synth -flatten 生成 $_ 门级网表，再配 yosys simlib 与 RTL 参考逐拍比对
# 另做手工 one-hot 与教科书 FSM 的行为对照
set -euo pipefail
cd "$(dirname "$0")"
exec 2>&1

bash gen-gate.sh

SIMLIB=/usr/share/yosys/simlib.v
echo "使用 simlib: ${SIMLIB}"

for tag in binary onehot auto; do
    echo "================ equiv sim_${tag} vs RTL ================"
    iverilog -g2012 -o "sim_${tag}.vvp" \
        "$SIMLIB" fsm_moore.v ref_wrap.v "netlist_sim_${tag}.v" tb_fsm.v
    vvp "sim_${tag}.vvp"
done

echo "================ manual one-hot vs fsm_moore ================"
iverilog -g2012 -o sim_manual.vvp fsm_moore.v fsm_manual_onehot.v tb_manual.v
vvp sim_manual.vvp
