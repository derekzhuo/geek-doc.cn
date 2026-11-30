#!/usr/bin/env bash
set -u -o pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT" || exit 2
RESULTS="$ROOT/results"
WORK_ROOT="${WORK_ROOT:-$ROOT/.work}"
export WORK_ROOT
export TRACE_RESULTS_DIR="$RESULTS"
mkdir -p "$RESULTS" "$WORK_ROOT"

run_phase() {
    local phase="$1"
    local injected="$2"
    local expected_rc="$3"
    local rc

    echo "===== PHASE $phase injected=$injected ====="
    export TRACE_PHASE="$phase"
    if [[ "$injected" == "1" ]]; then
        echo '$ BREAK_DONE_PULSE=1 python3 -m pytest -q test_regression.py'
        BREAK_DONE_PULSE=1 python3 -m pytest -q test_regression.py --junitxml="$RESULTS/$phase.xml"
        rc=$?
    else
        echo '$ python3 -m pytest -q test_regression.py'
        python3 -m pytest -q test_regression.py --junitxml="$RESULTS/$phase.xml"
        rc=$?
    fi
    printf '%s\n' "$rc" > "$RESULTS/$phase.exitcode"
    echo "RAW_EXIT_CODE phase=$phase code=$rc expected=$expected_rc"
    if [[ "$rc" -ne "$expected_rc" ]]; then
        echo "UNEXPECTED_EXIT_CODE phase=$phase"
        return 2
    fi
    return 0
}

run_phase baseline 0 0 || exit $?
run_phase failure 1 1 || exit $?
run_phase recovered 0 0 || exit $?
python3 verify_results.py || exit $?
python3 selftest_verify_results.py || exit $?
echo "ALL_PHASES_MATCH_EXPECTATIONS"
