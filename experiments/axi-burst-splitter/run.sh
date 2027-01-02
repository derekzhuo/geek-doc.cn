#!/usr/bin/env bash
# Reproduce the AXI burst splitter experiment (R051).
# Two configurations: MAXLEN=15 (16-beat sub-bursts) and MAXLEN=3 (4-beat
# sub-bursts) to exercise different split granularities.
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

run_cfg() {
    local maxlen="$1" tag="$2"
    iverilog -g2001 -o "sim_${tag}" -P tb.MAXLEN="${maxlen}" \
        rtl/axi_burst_splitter.v tb/tb_axi_burst_splitter.v
    vvp "sim_${tag}" > "results/vvp_${tag}.log"
    # archive per-config monitor streams so the ref model checks the right run
    mkdir -p "results/mon_${tag}"
    mv results/master_ar.txt results/slave_ar.txt results/slave_r.txt \
       results/master_r.txt results/master_aw.txt results/slave_aw.txt \
       results/slave_w.txt results/slave_b.txt results/master_b.txt "results/mon_${tag}/"
    python3 ref_model.py check "${maxlen}" "results/mon_${tag}" \
        > "results/check_${tag}_stdout.log" || true
    verilator --lint-only --top-module axi_burst_splitter -Wno-fatal \
        -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -GMAXLEN="${maxlen}" rtl/axi_burst_splitter.v \
        > "results/verilator_${tag}.log" 2>&1
    yosys -p "read_verilog rtl/axi_burst_splitter.v; hierarchy -top axi_burst_splitter -chparam MAXLEN ${maxlen}; proc; opt; check -assert; stat" \
        > "results/yosys_${tag}.log" 2>&1
    rm -f "sim_${tag}"
    {
        echo "===== MAXLEN=${maxlen} (${tag}) ====="
        echo "\$ vvp sim_${tag}"
        grep -E '^(PHASE=|TB_DONE|RESULT=)' "results/vvp_${tag}.log"
        echo "\$ python3 ref_model.py check ${maxlen}"
        cat "results/check_${tag}_stdout.log"
        echo "\$ verilator --lint-only -GMAXLEN=${maxlen}"
        echo "verilator_lint_lines=$(wc -l < "results/verilator_${tag}.log")"
        cat "results/verilator_${tag}.log"
        echo "\$ yosys ... check -assert; stat"
        grep -E 'Number of cells' "results/yosys_${tag}.log" | tail -n 1
        echo "yosys_warnings=$(grep -c '^Warning' "results/yosys_${tag}.log" || true) yosys_errors=$(grep -c '^ERROR' "results/yosys_${tag}.log" || true)"
    } >> results/run1.log
}

run_cfg 15 len16
run_cfg 3 len4

echo "RUN_COMPLETE log=results/run1.log"
