#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p build results

compile_and_run() {
  local name="$1"
  shift
  echo "+ iverilog -g2012 -Wall $* -s expression_matrix_tb -o build/${name}.vvp expression_matrix_tb.sv"
  iverilog -g2012 -Wall "$@" -s expression_matrix_tb \
    -o "build/${name}.vvp" expression_matrix_tb.sv
  echo "+ vvp build/${name}.vvp"
  vvp "build/${name}.vvp" > "results/${name}.log"
}

compile_and_run baseline
python3 check_results.py results/baseline.log | tee results/baseline.check.log
python3 self_test_checker.py results/baseline.log

compile_and_run mutant -DMUTANT_DROP_CASTS
set +e
python3 check_results.py results/mutant.log > results/mutant.check.log 2>&1
mutant_rc=$?
set -e
cat results/mutant.check.log
if [[ $mutant_rc -eq 0 ]]; then
  echo "MUTANT_SURVIVED name=drop_casts" >&2
  exit 1
fi
echo "MUTANT_REJECT name=drop_casts rc=${mutant_rc}"

compile_and_run recovered
python3 check_results.py results/recovered.log | tee results/recovered.check.log
cmp results/baseline.log results/recovered.log
echo "RECOVERY_PASS baseline_matches_recovered=1"
echo "RUN_PASS"
