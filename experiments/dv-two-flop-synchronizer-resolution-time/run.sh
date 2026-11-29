#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p results

compile_and_run() {
    name="$1"
    shift
    iverilog -g2012 -Wall -s tb_sync_resolution "$@" \
        -o "results/${name}.vvp" sync_resolution_model.sv tb_sync_resolution.sv
    set +e
    vvp "results/${name}.vvp" > "results/${name}.log" 2>&1
    status=$?
    set -e
    printf '%s\n' "$status" > "results/${name}.exit"
    return 0
}

compile_and_run normal
compile_and_run fault -DBYPASS_SECOND
compile_and_run recovery

normal_status=$(cat results/normal.exit)
fault_status=$(cat results/fault.exit)
recovery_status=$(cat results/recovery.exit)
[ "$normal_status" -eq 0 ]
[ "$fault_status" -eq 1 ]
[ "$recovery_status" -eq 0 ]

diff -u expected/normal.log results/normal.log
diff -u expected/fault.log results/fault.log
diff -u expected/recovery.log results/recovery.log
cmp -s results/normal.log results/recovery.log

# Verify every normal vector completed, rather than trusting only the exit code.
[ "$(grep -c '^VECTOR_END id=' results/normal.log)" -eq 8 ]
[ "$(grep -c '^AT_SECOND id=' results/normal.log)" -eq 8 ]
grep -F 'SUMMARY events=8 resolved=4 unresolved=4 second_determinate=4 second_indeterminate=4 direct_determinate=4 direct_indeterminate=4 checks=96 errors=0' results/normal.log >/dev/null
grep -F 'RESULT: PASS' results/normal.log >/dev/null

# The bypass must fail the exact exposure/hold checks on both event categories.
[ "$(grep -c '^CHECK_FAIL ' results/fault.log)" -eq 20 ]
[ "$(grep -c 'label=first_plus_1_two' results/fault.log)" -eq 8 ]
[ "$(grep -c 'label=before_second_two' results/fault.log)" -eq 8 ]
[ "$(grep -c 'label=after_resolution_two' results/fault.log)" -eq 4 ]
grep -F 'SUMMARY events=8 resolved=4 unresolved=4 second_determinate=4 second_indeterminate=4 direct_determinate=4 direct_indeterminate=4 checks=96 errors=20' results/fault.log >/dev/null
grep -F 'RESULT: FAIL' results/fault.log >/dev/null

# Restore the second stage and prove that every original failure disappears.
[ "$(grep -c '^VECTOR_END id=' results/recovery.log)" -eq 8 ]
[ "$(grep -c '^CHECK_FAIL ' results/recovery.log || true)" -eq 0 ]
grep -F 'SUMMARY events=8 resolved=4 unresolved=4 second_determinate=4 second_indeterminate=4 direct_determinate=4 direct_indeterminate=4 checks=96 errors=0' results/recovery.log >/dev/null
grep -F 'RESULT: PASS' results/recovery.log >/dev/null

{
    printf '%s\n' 'make run'
    cat results/normal.log results/fault.log results/recovery.log
} > results/run.log
printf 'NORMAL: 8 vectors, 96 checks, errors=0\n'
printf 'FAULT: bypass caught by 20 checks, original vvp exit=%s\n' "$fault_status"
printf 'RECOVERY: same 8 vectors, 96 checks, errors=0\n'
printf 'REGRESSION: PASS\n'
