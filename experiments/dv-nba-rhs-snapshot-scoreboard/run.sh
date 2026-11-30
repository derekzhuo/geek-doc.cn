#!/usr/bin/env bash
set -u

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
cd "$ROOT" || exit 90
mkdir -p build results
python3 model.py --write-vectors || exit 91

run_sim() {
    local name="$1"
    shift
    if ! iverilog -g2012 -Wall -s tb_pipe3 -o "build/${name}.vvp" rtl/pipe3.sv tb/tb_pipe3.sv; then
        echo "${name}_COMPILE_EXIT_CODE=1"
        return 92
    fi
    vvp "build/${name}.vvp" "$@" > "results/${name}.log" 2>&1
    local rc=$?
    printf '%s\n' "--- ${name} ---"
    command cat "results/${name}.log"
    echo "${name}_VVP_EXIT_CODE=${rc}"
    return "$rc"
}

run_sim normal
normal_rc=$?
python3 model.py --verify-normal results/normal.log
reference_rc=$?

run_sim fault +CHECK_ACTIVE
fault_rc=$?
if [ "$fault_rc" -ne 0 ] && command grep -q '^SCOREBOARD_FAIL checks=18 failures=15 sample=active$' results/fault.log; then
    fault_caught=1
else
    fault_caught=0
fi
echo "FAULT_EXPECTED_FAILURE_CAUGHT=${fault_caught}"

run_sim recovery
recovery_rc=$?
python3 model.py --verify-normal results/recovery.log
recovery_reference_rc=$?

normal_summary=0
recovery_summary=0
command grep -q '^SCOREBOARD_PASS checks=18 failures=0 sample=after_nba$' results/normal.log && normal_summary=1
command grep -q '^SCOREBOARD_PASS checks=18 failures=0 sample=after_nba$' results/recovery.log && recovery_summary=1

printf '%s\n' "=== EVIDENCE SUMMARY ==="
echo "NORMAL_RESULT checks=18 failures=0 raw_exit=${normal_rc} summary_match=${normal_summary}"
echo "FAULT_ACTIVE_RESULT checks=18 failures=15 raw_exit=${fault_rc} expected_failure_caught=${fault_caught}"
echo "RECOVERY_RESULT checks=18 failures=0 raw_exit=${recovery_rc} summary_match=${recovery_summary}"
echo "REFERENCE_RESULTS normal_exit=${reference_rc} recovery_exit=${recovery_reference_rc} cycles=6 value_comparisons_per_run=54"

if [ "$normal_rc" -eq 0 ] && [ "$fault_rc" -eq 1 ] && [ "$recovery_rc" -eq 0 ] && \
   [ "$reference_rc" -eq 0 ] && [ "$recovery_reference_rc" -eq 0 ] && \
   [ "$fault_caught" -eq 1 ] && [ "$normal_summary" -eq 1 ] && [ "$recovery_summary" -eq 1 ]; then
    echo "RUN_PASS raw_exits=0,1,0 normal_checks=18 fault_failures=15 recovery_checks=18"
    exit 0
fi

echo "RUN_FAIL raw_exits=${normal_rc},${fault_rc},${recovery_rc}"
exit 1
