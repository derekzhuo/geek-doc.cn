#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p build results
printf 'COMMAND make run\n'
yosys -V
iverilog -V 2>&1

for top in comb_default_before comb_full_else comb_full_case comb_default_overwrite; do
    yosys -ql "results/${top}.yosys.log" -p \
        "read_verilog -sv comb_variants.sv; hierarchy -check -top ${top}; proc; check; stat"
    printf 'TOOL_EXIT tool=yosys top=%s code=0\n' "$top"
done

yosys -ql results/comb_full_case_fixed.yosys.log -p \
    'read_verilog -sv -DFIX_CASE_MISSING comb_variants.sv; hierarchy -check -top comb_full_case; proc; check; stat'
yosys -ql results/comb_default_overwrite_fixed.yosys.log -p \
    'read_verilog -sv -DFIX_DEFAULT_OVERWRITE comb_variants.sv; hierarchy -check -top comb_default_overwrite; proc; check; stat'
printf 'TOOL_EXIT tool=yosys top=recovered_variants code=0\n'

iverilog -g2012 -Wall -s tb_comb_variants -o build/fault.vvp \
    comb_variants.sv tb_comb_variants.sv 2>&1 | tee results/fault.compile.log
set +e
vvp build/fault.vvp 2>&1 | tee results/fault.sim.log
fault_rc=${PIPESTATUS[0]}
set -e
printf 'TOOL_EXIT tool=vvp run=fault code=%s\n' "$fault_rc"

iverilog -g2012 -Wall -DFIX_CASE_MISSING -DFIX_DEFAULT_OVERWRITE \
    -s tb_comb_variants -o build/recovered.vvp \
    comb_variants.sv tb_comb_variants.sv 2>&1 | tee results/recovered.compile.log
set +e
vvp build/recovered.vvp 2>&1 | tee results/recovered.sim.log
recovered_rc=${PIPESTATUS[0]}
set -e
printf 'TOOL_EXIT tool=vvp run=recovered code=%s\n' "$recovered_rc"

node verify.mjs "$fault_rc" "$recovered_rc"
