#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p build results
exec > >(tee results/run1.log) 2>&1

echo "+ ./run.sh"
echo "+ iverilog -g2012 -Wall -s tb_clock_gate_enable -o build/normal.vvp clock_gates.sv tb_clock_gate_enable.sv"
iverilog -g2012 -Wall -s tb_clock_gate_enable -o build/normal.vvp clock_gates.sv tb_clock_gate_enable.sv

scenarios=(high_fall high_rise high_pulse low_window stable_low)
normal_pass=0
for scenario in "${scenarios[@]}"; do
    echo "+ vvp build/normal.vvp +SCENARIO=$scenario +VCD=results/$scenario.vcd"
    set +e
    vvp build/normal.vvp "+SCENARIO=$scenario" "+VCD=results/$scenario.vcd" 2>&1 | tee "results/normal_${scenario}.log"
    rc=${PIPESTATUS[0]}
    set -e
    echo "NORMAL_SCENARIO_EXIT scenario=$scenario code=$rc"
    if [[ $rc -eq 0 ]] && grep -q "TEST_PASS scenario=$scenario" "results/normal_${scenario}.log"; then
        normal_pass=$((normal_pass + 1))
    else
        echo "REGRESSION_FAIL normal scenario did not pass: $scenario"
        exit 1
    fi
done

echo "+ vvp build/normal.vvp +SCENARIO=high_fall +WRONG_REFERENCE +VCD=results/fault.vcd"
set +e
vvp build/normal.vvp +SCENARIO=high_fall +WRONG_REFERENCE +VCD=results/fault.vcd 2>&1 | tee results/fault.log
fault_rc=${PIPESTATUS[0]}
set -e
echo "FAULT_RAW_VVP_EXIT_CODE=$fault_rc"

if [[ $fault_rc -ne 0 ]] \
    && grep -q 'TEST_FAIL scenario=high_fall' results/fault.log \
    && grep -q 'STRUCT_SUMMARY output=and expected=0 actual=2' results/fault.log; then
    echo "FAULT_WRONG_REFERENCE_CAUGHT=yes"
else
    echo "FAULT_WRONG_REFERENCE_CAUGHT=no"
    exit 1
fi

echo "REGRESSION_PASS normal_cases=$normal_pass wrong_references_caught=1 fault_raw_exit=$fault_rc"
