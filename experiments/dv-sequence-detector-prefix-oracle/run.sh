#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
rm -rf build
mkdir -p build logs
trap 'rm -rf build' EXIT

python3 gen_stimulus.py build/stimulus.txt
iverilog -g2012 -Wall -s tb_sequence_detector_1101 \
  -o build/normal.vvp sequence_detector_1101.sv tb_sequence_detector_1101.sv
vvp build/normal.vvp +STIM=build/stimulus.txt | tee logs/normal-trace.log
python3 check_trace.py logs/normal-trace.log | tee logs/normal-check.log

grep -Fx 'BOUNDARY leading_zero step=2 expected=0 actual=0' logs/normal-check.log
grep -Fx 'BOUNDARY no_cross_reset step=15 history=0110 expected=0 actual=0' logs/normal-check.log
grep -Fx 'EVENT expected_hit step=6 history=01101' logs/normal-check.log
grep -Fx 'EVENT expected_hit step=9 history=01101101' logs/normal-check.log
grep -Fx 'EVENT expected_hit step=16 history=01101' logs/normal-check.log
grep -Fx 'SUMMARY steps=97 accepted=90 resets=7 expected_hits=9 actual_hits=9 mismatches=0' logs/normal-check.log
grep -Fx 'RESULT PASS steps=97 mismatches=0' logs/normal-check.log

iverilog -g2012 -Wall -DBUG_S11_ZERO_FALLBACK -s tb_sequence_detector_1101 \
  -o build/fault.vvp sequence_detector_1101.sv tb_sequence_detector_1101.sv
vvp build/fault.vvp +STIM=build/stimulus.txt | tee logs/fault-trace.log

set +e
python3 check_trace.py logs/fault-trace.log | tee logs/fault-check.log
checker_status=${PIPESTATUS[0]}
set -e
if [ "$checker_status" -eq 0 ]; then
  echo 'RUN_ERROR injected fallback fault was not detected'
  exit 1
fi
if [ "$checker_status" -ne 1 ]; then
  echo "RUN_ERROR unexpected checker status=$checker_status"
  exit 1
fi

grep -Fx 'MISMATCH step=6 rst_n=1 bit=1 actual=0 expected=1 history=01101' logs/fault-check.log
grep -Fx 'MISMATCH step=9 rst_n=1 bit=1 actual=0 expected=1 history=01101101' logs/fault-check.log
grep -Fx 'MISMATCH step=16 rst_n=1 bit=1 actual=0 expected=1 history=01101' logs/fault-check.log
grep -Fx 'SUMMARY steps=97 accepted=90 resets=7 expected_hits=9 actual_hits=0 mismatches=9' logs/fault-check.log
grep -Fx 'RESULT FAIL steps=97 mismatches=9' logs/fault-check.log

echo 'RUN_PASS normal_steps=97 seed=1101 fault_checker_status=1'
