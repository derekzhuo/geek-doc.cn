#!/usr/bin/env bash
set -u -o pipefail
cd "$(dirname "$0")"
printf '$ bash run.sh\n'

EXPECTED_FAULT_ERRORS=52
EXPECTED_FAULT_DIAG="DIAG first_cycle=5 expected_seq=0 actual_seq=1002"

mkdir -p build logs
python3 gen_vectors.py

printf '%s\n' 'COMPILE normal'
iverilog -g2012 -Wall -s tb_shift_delay_line -o build/normal.vvp \
  shift_delay_line.sv tb_shift_delay_line.sv || exit 1
vvp build/normal.vvp > logs/normal-trace.log
normal_sim_status=$?
cat logs/normal-trace.log
python3 check_trace.py logs/normal-trace.log normal | tee logs/normal-check.log
normal_check_status=${PIPESTATUS[0]}
printf 'NORMAL_STATUS sim=%d check=%d\n' "$normal_sim_status" "$normal_check_status"
if [ "$normal_sim_status" -ne 0 ] || [ "$normal_check_status" -ne 0 ]; then
    exit 1
fi

printf '%s\n' 'COMPILE fault BUG_IGNORE_ENABLE'
iverilog -g2012 -Wall -DBUG_IGNORE_ENABLE -s tb_shift_delay_line \
  -o build/fault.vvp shift_delay_line.sv tb_shift_delay_line.sv || exit 1
vvp build/fault.vvp > logs/fault-trace.log
fault_sim_status=$?
cat logs/fault-trace.log
set +e
python3 check_trace.py logs/fault-trace.log fault | tee logs/fault-check.log
fault_check_status=${PIPESTATUS[0]}
set -e
printf 'FAULT_STATUS sim=%d check=%d\n' "$fault_sim_status" "$fault_check_status"

if [ "$fault_sim_status" -ne 0 ] || [ "$fault_check_status" -ne 1 ]; then
    printf '%s\n' 'RUN_FAIL fault process status did not match the contract'
    exit 1
fi
if ! grep -Fqx "CHECK_SUMMARY trace=fault cycles=44 checks=133 errors=$EXPECTED_FAULT_ERRORS output_cycles=24 max_wall_age=3 max_enable_age=4" logs/fault-check.log; then
    printf '%s\n' 'RUN_FAIL fault error count or summary changed'
    exit 1
fi
if ! grep -Fqx "$EXPECTED_FAULT_DIAG" logs/fault-check.log; then
    printf '%s\n' 'RUN_FAIL fixed fault diagnosis was not observed'
    exit 1
fi
printf 'FAULT_EXPECTED_FAIL errors=%d raw_checker_status=%d\n' \
  "$EXPECTED_FAULT_ERRORS" "$fault_check_status"
printf '%s\n' 'RUN_PASS normal_errors=0 fault_detection=exact'
