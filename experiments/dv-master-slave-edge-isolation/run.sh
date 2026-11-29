#!/usr/bin/env bash
set -u

MODE="${1:-all}"
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
cd "$ROOT" || exit 2
mkdir -p build results

exec > >(tee results/run1.log) 2>&1

printf 'COMMAND=make %s\n' "$([ "$MODE" = all ] && printf run || printf '%s' "$MODE")"
printf 'ROOT=$ROOT\n'
printf 'DATE=2026-11-30\n'
printf '%s\n' 'MODEL=zero-delay behavioral latches; timescale=1ns/1ps'
printf '%s\n' 'COMMAND=iverilog -V'
iverilog -V 2>&1
printf '%s\n' 'COMMAND=vvp -V'
vvp -V 2>&1

run_normal() {
    printf '%s\n' 'COMMAND=iverilog -g2012 -Wall -s tb_master_slave -o build/normal.vvp master_slave_ff.sv tb_master_slave.sv'
    iverilog -g2012 -Wall -s tb_master_slave -o build/normal.vvp master_slave_ff.sv tb_master_slave.sv
    local compile_rc=$?
    printf 'NORMAL_COMPILE_EXIT_CODE=%d\n' "$compile_rc"
    if [ "$compile_rc" -ne 0 ]; then
        return "$compile_rc"
    fi
    printf '%s\n' 'COMMAND=vvp build/normal.vvp +VCD=results/normal.vcd'
    vvp build/normal.vvp +VCD=results/normal.vcd > results/normal.log 2>&1
    local sim_rc=$?
    cat results/normal.log
    printf 'NORMAL_VVP_EXIT_CODE=%d\n' "$sim_rc"
    return "$sim_rc"
}

run_fault() {
    printf '%s\n' 'COMMAND=iverilog -g2012 -Wall -DBUG_REVERSED_PHASE -s tb_master_slave -o build/fault.vvp master_slave_ff.sv tb_master_slave.sv'
    iverilog -g2012 -Wall -DBUG_REVERSED_PHASE -s tb_master_slave -o build/fault.vvp master_slave_ff.sv tb_master_slave.sv
    local compile_rc=$?
    printf 'FAULT_COMPILE_EXIT_CODE=%d\n' "$compile_rc"
    if [ "$compile_rc" -ne 0 ]; then
        return "$compile_rc"
    fi
    printf '%s\n' 'COMMAND=vvp build/fault.vvp +VCD=results/fault.vcd'
    vvp build/fault.vvp +VCD=results/fault.vcd > results/fault.log 2>&1
    local sim_rc=$?
    cat results/fault.log
    printf 'FAULT_VVP_EXIT_CODE=%d\n' "$sim_rc"
    if [ "$sim_rc" -ne 0 ] && grep -q '^TEST_FAIL ' results/fault.log && grep -q 'verdict=FAIL' results/fault.log; then
        printf 'FAULT_MUTATION_CAUGHT=yes\n'
        return 0
    fi
    printf 'FAULT_MUTATION_CAUGHT=no\n'
    return 1
}

overall_rc=0
if [ "$MODE" = all ] || [ "$MODE" = normal ]; then
    run_normal
    normal_rc=$?
    if [ "$normal_rc" -ne 0 ]; then
        overall_rc=1
    fi
fi
if [ "$MODE" = all ] || [ "$MODE" = fault ]; then
    run_fault
    fault_target_rc=$?
    if [ "$fault_target_rc" -ne 0 ]; then
        overall_rc=1
    fi
fi

if [ "$MODE" = all ] && [ "$overall_rc" -eq 0 ]; then
    printf 'REGRESSION_PASS normal_exit=0 fault_exit=nonzero expected_failure_caught=yes\n'
elif [ "$overall_rc" -eq 0 ]; then
    printf 'REQUESTED_TARGET_PASS mode=%s\n' "$MODE"
else
    printf 'REGRESSION_FAIL mode=%s\n' "$MODE"
fi
printf 'MAKE_TARGET_EXIT_CODE=%d\n' "$overall_rc"
exit "$overall_rc"
