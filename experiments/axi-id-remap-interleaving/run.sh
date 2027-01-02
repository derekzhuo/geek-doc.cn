#!/usr/bin/env bash
# Reproduce the AXI ID remap / interleaving experiment (R050).
# Two modes: remap (distinct slave IDs) and conflict (colliding remap + full table),
# plus a MUTANT=1 negative control with broken owner routing.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$ROOT"
mkdir -p results

{
    echo "\$ iverilog -V | head -1"
    iverilog -V | head -n 1
    echo "\$ verilator --version"
    verilator --version
    echo "\$ yosys -V"
    yosys -V 2>&1 | head -n 1 || true
} > results/tool-versions.log

echo "\$ bash run.sh" > results/run1.log

run_mode() {
    local mode="$1" nent="$2" tag="$3"
    iverilog -g2001 -o "sim_${tag}" -P tb.NENT="${nent}" -P tb.MODE="${mode}" \
        rtl/axi_id_remap.v tb/tb_axi_id_remap.v
    vvp "sim_${tag}" > "results/vvp_${tag}.log"
    python3 ref_model.py check "${mode}" > "results/check_${tag}_stdout.log" || true
    verilator --lint-only --top-module axi_id_remap -Wno-fatal \
        -GMIDW=2 -GSIDW=3 -GNENT="${nent}" rtl/axi_id_remap.v \
        > "results/verilator_${tag}.log" 2>&1
    yosys -p "read_verilog rtl/axi_id_remap.v; hierarchy -top axi_id_remap -chparam NENT ${nent}; proc; opt; check -assert; stat" \
        > "results/yosys_${tag}.log" 2>&1
    rm -f "sim_${tag}"
    {
        echo "===== MODE=${mode} NENT=${nent} (${tag}) ====="
        echo "\$ vvp sim_${tag}"
        grep -E '^(PHASE=|TB_DONE|RESULT=)' "results/vvp_${tag}.log"
        echo "\$ python3 ref_model.py check ${mode}"
        cat "results/check_${tag}_stdout.log"
        echo "\$ verilator --lint-only -GNENT=${nent}"
        echo "verilator_lint_lines=$(wc -l < "results/verilator_${tag}.log")"
        cat "results/verilator_${tag}.log"
        echo "\$ yosys ... check -assert; stat"
        grep -E 'Number of cells' "results/yosys_${tag}.log" | tail -n 1
        echo "yosys_warnings=$(grep -c '^Warning' "results/yosys_${tag}.log" || true) yosys_errors=$(grep -c '^ERROR' "results/yosys_${tag}.log" || true)"
    } >> results/run1.log
}

run_mode 0 8 remap
run_mode 1 4 conflict

# negative control: broken owner routing must be caught by the reference model
iverilog -g2001 -P tb.MODE=0 -P tb.NENT=8 -P tb.MUTANT=1 -o sim_mutant \
    rtl/axi_id_remap.v tb/tb_axi_id_remap.v
vvp sim_mutant > results/vvp_mutant.log || true
python3 ref_model.py check 0 > results/check_mutant_stdout.log || true
rm -f sim_mutant
{
    echo "===== MUTANT=1 (owner routing broken, expect FAIL) ====="
    echo "\$ vvp sim_mutant"
    grep -E '^(TB_DONE|RESULT=)' results/vvp_mutant.log || true
    echo "\$ python3 ref_model.py check 0"
    cat results/check_mutant_stdout.log
} >> results/run1.log

echo "RUN_COMPLETE log=results/run1.log"
