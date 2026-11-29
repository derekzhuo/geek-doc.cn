#!/bin/sh
set -u

mkdir -p build results
rm -f results/run1.log results/run1.tmp

run_regression() {
    echo "COMMAND: iverilog -V"
    iverilog -V 2>&1 | sed -n '1p'
    echo "COMMAND: make normal"
    make normal
    normal_status=$?
    echo "NORMAL_MAKE_EXIT_CODE=$normal_status"

    echo "COMMAND: make fault"
    make fault
    fault_status=$?
    echo "FAULT_EXPECTED_FAILURE_TARGET_EXIT_CODE=$fault_status"

    if [ "$normal_status" -eq 0 ] && [ "$fault_status" -eq 0 ] && \
       grep -q '^TEST_PASS checks=7 errors=0' results/normal.log && \
       grep -q '^TEST_FAIL checks=7 errors=' results/fault.log; then
        regression=0
    else
        regression=1
    fi

    echo "REGRESSION_EXIT_CODE=$regression"
    return "$regression"
}

run_regression > results/run1.tmp 2>&1
status=$?
cat results/run1.tmp | tee results/run1.log
rm -f results/run1.tmp
exit "$status"
