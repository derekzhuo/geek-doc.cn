#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")"
mkdir -p build results

echo '$ ./run.sh'
echo '$ iverilog -g2012 -Wall -s tb_reset_assertion -o build/normal.vvp reset_duts.sv tb_reset_assertion.sv'
iverilog -g2012 -Wall -s tb_reset_assertion -o build/normal.vvp \
    reset_duts.sv tb_reset_assertion.sv
normal_compile=$?
if [ "$normal_compile" -ne 0 ]; then
    echo "RUN_FAIL normal_compile=$normal_compile"
    exit 1
fi

echo '$ vvp build/normal.vvp'
vvp build/normal.vvp 2>&1 | tee results/normal.log
normal_vvp=${PIPESTATUS[0]}
echo "RAW_VVP_EXIT normal=$normal_vvp"
if [ "$normal_vvp" -ne 0 ]; then
    echo "RUN_FAIL unexpected_normal_vvp=$normal_vvp"
    exit 1
fi

if ! grep -q '^TEST_PASS checks=48 errors=0$' results/normal.log; then
    echo "RUN_FAIL unexpected_normal_diagnostic"
    exit 1
fi

echo '$ iverilog -g2012 -Wall -DMUTATE_ASYNC_SENSITIVITY -s tb_reset_assertion -o build/fault.vvp reset_duts.sv tb_reset_assertion.sv'
iverilog -g2012 -Wall -DMUTATE_ASYNC_SENSITIVITY \
    -s tb_reset_assertion -o build/fault.vvp \
    reset_duts.sv tb_reset_assertion.sv
fault_compile=$?
if [ "$fault_compile" -ne 0 ]; then
    echo "RUN_FAIL fault_compile=$fault_compile"
    exit 1
fi

echo '$ vvp build/fault.vvp'
vvp build/fault.vvp 2>&1 | tee results/fault.log
fault_vvp=${PIPESTATUS[0]}
echo "RAW_VVP_EXIT fault=$fault_vvp"
if [ "$fault_vvp" -eq 0 ]; then
    echo "RUN_FAIL fault_was_not_detected"
    exit 1
fi
if ! grep -q '^TEST_FAIL checks=48 errors=5$' results/fault.log; then
    echo "RUN_FAIL unexpected_fault_summary"
    exit 1
fi
expected_faults=(
    'CHECK name=case0_async_reset_time actual_ns=15 expected_ns=13 verdict=FAIL'
    'CHECK name=case1_async_reset_time actual_ns=55 expected_ns=53 verdict=FAIL'
    'CHECK name=case2_async_reset_time actual_ns=-1 expected_ns=97 verdict=FAIL'
    'CHECK name=case2_async_rise_time actual_ns=-1 expected_ns=105 verdict=FAIL'
    'CHECK name=case3_async_reset_time actual_ns=145 expected_ns=137 verdict=FAIL'
)
for diagnostic in "${expected_faults[@]}"; do
    if ! grep -Fqx "$diagnostic" results/fault.log; then
        echo "RUN_FAIL missing_expected_fault_diagnostic"
        exit 1
    fi
done

echo "EXPECTED_FAILURE_PASS fault_vvp=$fault_vvp"
echo "RUN_PASS normal_vvp=$normal_vvp fault_vvp=$fault_vvp"
exit 0
