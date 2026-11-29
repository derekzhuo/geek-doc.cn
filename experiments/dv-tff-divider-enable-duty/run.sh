#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p build results
exec > >(tee results/run1.log) 2>&1

echo "+ make run"
echo "+ iverilog -g2012 -Wall -s tb_tff_enable -o build/normal.vvp tff_enable.sv tb_tff_enable.sv"
iverilog -g2012 -Wall -s tb_tff_enable -o build/normal.vvp tff_enable.sv tb_tff_enable.sv

normal_pass=0
for scenario in free fixed sparse; do
  echo "+ vvp build/normal.vvp +SCENARIO=$scenario"
  set +e
  vvp build/normal.vvp "+SCENARIO=$scenario" 2>&1 | tee "results/normal_${scenario}.log"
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

echo "+ iverilog -g2012 -Wall -DBUG_IGNORE_ENABLE -s tb_tff_enable -o build/fault.vvp tff_enable.sv tb_tff_enable.sv"
iverilog -g2012 -Wall -DBUG_IGNORE_ENABLE -s tb_tff_enable -o build/fault.vvp tff_enable.sv tb_tff_enable.sv

echo "+ vvp build/fault.vvp +SCENARIO=sparse"
set +e
vvp build/fault.vvp +SCENARIO=sparse 2>&1 | tee results/fault.log
fault_rc=${PIPESTATUS[0]}
set -e
echo "FAULT_RAW_VVP_EXIT_CODE=$fault_rc"

if [[ $fault_rc -ne 0 ]] && grep -q 'TEST_FAIL scenario=sparse' results/fault.log && grep -q 'verdict=FAIL' results/fault.log; then
  echo "FAULT_MUTATION_CAUGHT=yes"
else
  echo "FAULT_MUTATION_CAUGHT=no"
  exit 1
fi

echo "REGRESSION_PASS normal_cases=$normal_pass fault_mutations_caught=1"
