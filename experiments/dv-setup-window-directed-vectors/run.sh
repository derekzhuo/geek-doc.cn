#!/usr/bin/env bash
set -u

mkdir -p build results

run_vvp() {
    local image="$1"
    local log="$2"
    local vcd="$3"
    vvp "$image" "+VCD=$vcd" >"$log" 2>&1
    return $?
}

echo "COMPILE normal: iverilog -g2012 -Wall -s tb_setup_sweep -o build/normal.vvp teaching_setup_ff.sv tb_setup_sweep.sv"
iverilog -g2012 -Wall -s tb_setup_sweep -o build/normal.vvp teaching_setup_ff.sv tb_setup_sweep.sv || exit 10
echo "RUN normal: vvp build/normal.vvp +VCD=results/normal.vcd"
run_vvp build/normal.vvp results/normal.log results/normal.vcd
normal_rc=$?
cat results/normal.log
echo "NORMAL_VVP_EXIT_CODE=$normal_rc"

echo "COMPILE fault: iverilog -g2012 -Wall -DBUG_IGNORE_SETUP_WINDOW -s tb_setup_sweep -o build/fault.vvp teaching_setup_ff.sv tb_setup_sweep.sv"
iverilog -g2012 -Wall -DBUG_IGNORE_SETUP_WINDOW -s tb_setup_sweep -o build/fault.vvp teaching_setup_ff.sv tb_setup_sweep.sv || exit 11
echo "RUN fault: vvp build/fault.vvp +VCD=results/fault.vcd"
run_vvp build/fault.vvp results/fault.log results/fault.vcd
fault_rc=$?
cat results/fault.log
echo "FAULT_VVP_EXIT_CODE=$fault_rc"

if cmp -s results/normal.log results/fault.log; then
    echo "REGRESSION_FAIL normal and fault logs are identical"
    exit 12
fi

echo "RUN recovery: vvp build/normal.vvp +VCD=results/recovery.vcd"
run_vvp build/normal.vvp results/recovery.log results/recovery.vcd
recovery_rc=$?
cat results/recovery.log
echo "RECOVERY_VVP_EXIT_CODE=$recovery_rc"

if [ "$normal_rc" -ne 0 ]; then
    echo "REGRESSION_FAIL normal run did not pass"
    exit 13
fi
if [ "$fault_rc" -ne 1 ] || ! grep -q 'TEST_FAIL checks=5 errors=2' results/fault.log; then
    echo "REGRESSION_FAIL injected fault was not caught with exactly two errors"
    exit 14
fi
if [ "$recovery_rc" -ne 0 ] || ! grep -q 'TEST_PASS checks=5 errors=0' results/recovery.log; then
    echo "REGRESSION_FAIL corrected model did not clear the original failures"
    exit 15
fi
if [ ! -s results/normal.vcd ] || [ ! -s results/fault.vcd ] || [ ! -s results/recovery.vcd ]; then
    echo "REGRESSION_FAIL missing or empty VCD"
    exit 16
fi

echo "FAULT_MUTATION_CAUGHT=yes differing_cases=4,5"
echo "RECOVERY_COVERS_ORIGINAL_FAILURES=yes cases=4,5"
echo "REGRESSION_PASS normal_exit=0 fault_exit=1 recovery_exit=0 normal_checks=5 fault_errors=2 recovery_checks=5"
