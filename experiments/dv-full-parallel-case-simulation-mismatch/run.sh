#!/usr/bin/env bash
set -u
set -o pipefail
cd "$(dirname "$0")"
printf '%s\n' 'bash -x ./run.sh'
set -x

rm -rf build results
mkdir -p build results

iverilog -V
vvp -V
yosys -V

modules=(
    full_case_base
    full_case_directive
    full_case_fixed
    parallel_case_base
    parallel_case_directive
    parallel_case_fixed
)

set +e
for name in "${modules[@]}"; do
    yosys -l "results/${name}-yosys.log" \
        -p "read_verilog ${name}.v; hierarchy -top ${name}; proc; opt; stat; write_verilog -noattr build/${name}_net.v"
    rc=$?
    printf 'RAW synthesis_%s_exit=%d\n' "$name" "$rc"
    if [ "$rc" -ne 0 ]; then
        exit "$rc"
    fi
done

iverilog -g2012 -s tb_case_directives -o build/rtl.vvp \
    full_case_base.v full_case_directive.v full_case_fixed.v \
    parallel_case_base.v parallel_case_directive.v parallel_case_fixed.v \
    tb_case_directives.v
rtl_compile_rc=$?
printf 'RAW rtl_compile_exit=%d\n' "$rtl_compile_rc"
if [ "$rtl_compile_rc" -ne 0 ]; then
    exit "$rtl_compile_rc"
fi

if [ -n "${YOSYS_SIMCELLS:-}" ]; then
    simcells=$YOSYS_SIMCELLS
else
    simcells="$(yosys-config --datdir)/simcells.v"
fi
if [ ! -f "$simcells" ]; then
    printf 'Cannot find Yosys simcells.v; set YOSYS_SIMCELLS\n'
    exit 1
fi

iverilog -g2012 -s tb_case_directives -o build/gate.vvp \
    "$simcells" \
    build/full_case_base_net.v build/full_case_directive_net.v \
    build/full_case_fixed_net.v build/parallel_case_base_net.v \
    build/parallel_case_directive_net.v build/parallel_case_fixed_net.v \
    tb_case_directives.v
gate_compile_rc=$?
printf 'RAW gate_compile_exit=%d\n' "$gate_compile_rc"
if [ "$gate_compile_rc" -ne 0 ]; then
    exit "$gate_compile_rc"
fi

vvp build/rtl.vvp +MODE=rtl_fault 2>&1 | tee results/rtl-fault.log
rtl_fault_rc=${PIPESTATUS[0]}
printf 'RAW rtl_fault_vvp_exit=%d\n' "$rtl_fault_rc"

vvp build/gate.vvp +MODE=gate_fault 2>&1 | tee results/gate-fault.log
gate_fault_rc=${PIPESTATUS[0]}
printf 'RAW gate_fault_vvp_exit=%d\n' "$gate_fault_rc"

vvp build/rtl.vvp +MODE=fixed_rtl 2>&1 | tee results/fixed-rtl.log
fixed_rtl_rc=${PIPESTATUS[0]}
printf 'RAW fixed_rtl_vvp_exit=%d\n' "$fixed_rtl_rc"

vvp build/gate.vvp +MODE=fixed_gate 2>&1 | tee results/fixed-gate.log
fixed_gate_rc=${PIPESTATUS[0]}
printf 'RAW fixed_gate_vvp_exit=%d\n' "$fixed_gate_rc"
set -e

require_line() {
    local file=$1
    local text=$2
    if ! grep -Fq "$text" "$file"; then
        printf 'MISSING expected text in %s: %s\n' "$file" "$text"
        exit 1
    fi
}

if [ "$rtl_fault_rc" -ne 1 ] || [ "$gate_fault_rc" -ne 1 ] || \
   [ "$fixed_rtl_rc" -ne 0 ] || [ "$fixed_gate_rc" -ne 0 ]; then
    printf 'FAIL unexpected raw exit code combination\n'
    exit 1
fi

require_line results/rtl-fault.log \
    'SUMMARY rtl_fault: baseline_directive_diffs=0 spec_diffs=6 FAIL'
require_line results/gate-fault.log \
    'SUMMARY gate_fault: full_diffs=2 parallel_diffs=1 FAIL'
require_line results/gate-fault.log \
    'MISMATCH gate_full_base_vs_directive sel=10 base=1 directive=x'
require_line results/gate-fault.log \
    'MISMATCH gate_parallel_base_vs_directive req=11 base=0 directive=1'
require_line results/fixed-rtl.log \
    'SUMMARY fixed_rtl: full_diffs=0 parallel_diffs=0 PASS'
require_line results/fixed-gate.log \
    'SUMMARY fixed_gate: full_diffs=0 parallel_diffs=0 PASS'
require_line results/full_case_directive-yosys.log \
    "Warning: Encountered \`full_case' comment!"
require_line results/parallel_case_directive-yosys.log \
    "Warning: Encountered \`parallel_case' comment!"
require_line results/full_case_base-yosys.log \
    'Latch inferred for signal'
require_line results/full_case_directive-yosys.log \
    'No latch inferred for signal'

printf 'SUMMARY regression: rtl_fault=DETECTED gate_fault=DETECTED fixed_rtl=PASS fixed_gate=PASS PASS\n'
