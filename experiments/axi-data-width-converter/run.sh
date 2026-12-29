#!/usr/bin/env bash
# Reproduce both width-converter configurations (upsizer M=4/S=16, downsizer M=16/S=4).
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$ROOT"
mkdir -p results vectors

{
    echo "\$ iverilog -V | head -1"
    iverilog -V | head -n 1
    echo "\$ verilator --version"
    verilator --version
    echo "\$ yosys -V"
    yosys -V 2>&1 | head -n 1 || true
} > results/tool-versions.log

echo "\$ bash run.sh" > results/run1.log
for mode in up down; do
    if [ "$mode" = up ]; then MB=4; SB=16; else MB=16; SB=4; fi
    python3 ref_model.py gen "$mode"
    iverilog -g2001 -o sim_${mode} -P tb.M_BYTES=$MB -P tb.S_BYTES=$SB \
        rtl/byte_width_fifo.v rtl/axi_width_converter.v tb/tb_axi_width_converter.v
    vvp sim_${mode} > results/vvp_${mode}.log
    python3 ref_model.py check "$mode" > results/check_${mode}_stdout.log || true
    verilator --lint-only --top-module axi_width_converter -Wno-fatal \
        -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC \
        -GM_BYTES=$MB -GS_BYTES=$SB rtl/byte_width_fifo.v rtl/axi_width_converter.v \
        > results/verilator_${mode}.log 2>&1
    yosys -p "read_verilog rtl/byte_width_fifo.v rtl/axi_width_converter.v; hierarchy -top axi_width_converter; proc; opt; check -assert; stat" \
        > results/yosys_${mode}.log 2>&1
    rm -f sim_${mode}
    {
        echo "===== MODE=$mode M_BYTES=$MB S_BYTES=$SB ====="
        echo "\$ python3 ref_model.py gen $mode" >> /dev/null
        echo "\$ vvp sim_${mode}"
        tail -n 2 results/vvp_${mode}.log
        echo "\$ python3 ref_model.py check $mode"
        cat results/check_${mode}_stdout.log
        echo "\$ verilator --lint-only -GM_BYTES=$MB -GS_BYTES=$SB"
        echo "verilator_lint_lines=$(wc -l < results/verilator_${mode}.log)"
        cat results/verilator_${mode}.log
        echo "\$ yosys ... check -assert; stat"
        grep -E 'Number of cells' results/yosys_${mode}.log | tail -n 4
        echo "yosys_warnings=$(grep -c '^Warning' results/yosys_${mode}.log || true) yosys_errors=$(grep -c '^ERROR' results/yosys_${mode}.log || true)"
    } >> results/run1.log
done
echo "RUN_COMPLETE log=results/run1.log"
