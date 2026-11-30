#!/usr/bin/env bash
set -u -o pipefail

cd "$(dirname "$0")" || exit 1
rm -rf results
mkdir -p results

printf '$ bash run.sh\n'
printf 'DATE=2026-12-01\n'

run_tool() {
    local expected="$1"
    local label="$2"
    shift 2
    printf '\n=== %s ===\n$' "$label"
    printf ' %s' "$@"
    printf '\n'
    "$@" > "results/${label}.log" 2>&1
    local rc=$?
    printf 'TOOL_EXIT label=%s expected=%s actual=%s\n' "$label" "$expected" "$rc"
    if [ "$rc" -ne "$expected" ]; then
        printf 'RUN_FAIL unexpected exit for %s\n' "$label"
        exit 1
    fi
}

require_line() {
    local file="$1"
    local line="$2"
    if ! grep -Fqx -- "$line" "$file"; then
        printf 'RUN_FAIL missing exact line in %s: %s\n' "$file" "$line"
        exit 1
    fi
}

run_tool 0 iverilog_version iverilog -V
run_tool 0 vvp_version vvp -V
run_tool 0 yosys_version yosys -V
grep -m1 '^Icarus Verilog version' results/iverilog_version.log
grep -m1 '^Icarus Verilog runtime version' results/vvp_version.log
grep -m1 '^Yosys ' results/yosys_version.log

run_tool 0 rtl_compile iverilog -g2012 -Wall -s tb_rtl \
    -o results/rtl.vvp rtl_variants.v tb_rtl.sv
run_tool 0 rtl_sim vvp results/rtl.vvp
cat results/rtl_sim.log
require_line results/rtl_sim.log 'RTL_PASS vectors=32 errors=0'

for top in mutex_if mutex_case_parallel overlap_if overlap_case_ordered overlap_case_parallel; do
    run_tool 0 "synth_${top}" yosys -p \
        "read_verilog rtl_variants.v; hierarchy -check -top ${top}; proc; opt; techmap; opt; stat; write_verilog -noattr results/${top}_netlist.v"
    grep -E '^=== |Number of cells:|[[:space:]]\$_' "results/synth_${top}.log"
done

run_tool 0 sat_mutex yosys -p \
    'read_verilog rtl_variants.v; proc; opt; techmap; opt; miter -equiv -flatten mutex_if mutex_case_parallel mutex_miter; sat -verify -prove trigger 0 -show-inputs -show-outputs mutex_miter'
run_tool 0 sat_overlap_ordered yosys -p \
    'read_verilog rtl_variants.v; proc; opt; techmap; opt; miter -equiv -flatten overlap_if overlap_case_ordered ordered_miter; sat -verify -prove trigger 0 -show-inputs -show-outputs ordered_miter'
run_tool 0 sat_overlap_parallel_witness yosys -p \
    'read_verilog rtl_variants.v; proc; opt; techmap; opt; miter -equiv -flatten overlap_if overlap_case_parallel overlap_miter; sat -prove trigger 0 -show-inputs -show-outputs overlap_miter'
run_tool 1 sat_overlap_parallel_verify yosys -p \
    'read_verilog rtl_variants.v; proc; opt; techmap; opt; miter -equiv -flatten overlap_if overlap_case_parallel overlap_miter; sat -verify -prove trigger 0 -show-inputs -show-outputs overlap_miter'
for log in sat_mutex sat_overlap_ordered sat_overlap_parallel_witness sat_overlap_parallel_verify; do
    grep -E 'SAT proof finished|\\in_|\\trigger|ERROR:' "results/${log}.log"
done
require_line results/sat_mutex.log 'SAT proof finished - no model found: SUCCESS!'
require_line results/sat_overlap_ordered.log 'SAT proof finished - no model found: SUCCESS!'
require_line results/sat_overlap_parallel_witness.log 'SAT proof finished - model found: FAIL!'
require_line results/sat_overlap_parallel_witness.log '  \in_data_hi                0         0             0'
require_line results/sat_overlap_parallel_witness.log '  \in_data_lo                1         1             1'
require_line results/sat_overlap_parallel_witness.log '  \in_req_hi                 1         1             1'
require_line results/sat_overlap_parallel_witness.log '  \in_req_lo                 1         1             1'
require_line results/sat_overlap_parallel_verify.log 'ERROR: Called with -verify and proof did fail!'

run_tool 0 parallel_compile iverilog -g2012 -Wall -Wno-timescale \
    -DDUT_PARALLEL -s tb_overlap_netlist -o results/parallel.vvp \
    results/overlap_case_parallel_netlist.v tb_overlap_netlist.sv
run_tool 1 parallel_netlist_sim vvp results/parallel.vvp
cat results/parallel_netlist_sim.log
require_line results/parallel_netlist_sim.log 'NETLIST_MISMATCH vector=13 req_hi=1 req_lo=1 data_hi=0 data_lo=1 actual=1 expected=0'
require_line results/parallel_netlist_sim.log 'FATAL: tb_overlap_netlist.sv:45: NETLIST_FAIL vectors=16 errors=1'
mismatch_count=$(grep -c '^NETLIST_MISMATCH' results/parallel_netlist_sim.log)
if [ "$mismatch_count" -ne 1 ]; then
    printf 'RUN_FAIL expected exactly one mismatch, actual=%s\n' "$mismatch_count"
    exit 1
fi

run_tool 0 recovered_compile iverilog -g2012 -Wall -Wno-timescale \
    -s tb_overlap_netlist -o results/recovered.vvp \
    results/overlap_case_ordered_netlist.v tb_overlap_netlist.sv
run_tool 0 recovered_netlist_sim vvp results/recovered.vvp
run_tool 0 recovered_netlist_rerun vvp results/recovered.vvp
cat results/recovered_netlist_sim.log
require_line results/recovered_netlist_sim.log 'NETLIST_PASS vectors=16 errors=0'
require_line results/recovered_netlist_rerun.log 'NETLIST_PASS vectors=16 errors=0'
if ! cmp -s results/recovered_netlist_sim.log results/recovered_netlist_rerun.log; then
    printf 'RUN_FAIL recovery rerun is not identical\n'
    exit 1
fi

rm -f results/*.vvp

printf '\nRUN_PASS rtl_vectors=32 netlist_vectors=16 mismatch_vectors=1 recovery_match=16 sat_proofs=2 sat_counterexamples=1\n'
printf 'RUN_EXIT code=0\n'
