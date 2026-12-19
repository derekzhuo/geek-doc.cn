#!/usr/bin/env bash
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PYTHON="${PYTHON:-python3}"
MODE="${1:-all}"

mkdir -p "$ROOT/logs" "$ROOT/results/events"
: > "$ROOT/results/summary.txt"
overall=0

run_one() {
    local name="$1"
    local hold="$2"
    local fault="$3"
    local tests="$4"
    local expectation="$5"
    local pattern="$6"
    local log="$ROOT/logs/${name}.log"
    local status

    local args=(--name "$name" --hold "$hold" --tests "$tests")
    if [[ "$fault" != "none" ]]; then
        args+=(--fault "$fault")
    fi

    (
        cd "$ROOT" || exit 99
        "$PYTHON" run.py "${args[@]}"
    ) > "$log" 2>&1
    status=$?

    printf 'exit=%s %s\n' "$status" "$name"
    printf 'exit=%s %s\n' "$status" "$name" >> "$ROOT/results/summary.txt"

    if [[ "$expectation" == "positive" ]]; then
        if [[ "$status" -ne 0 ]]; then
            overall=1
            printf 'UNEXPECTED_POSITIVE_FAILURE %s\n' "$name"
        fi
    else
        if [[ "$status" -eq 0 ]]; then
            overall=1
            printf 'INVALID_NEGATIVE %s: simulation unexpectedly passed\n' "$name"
            printf 'INVALID_NEGATIVE %s: passed\n' "$name" >> "$ROOT/results/summary.txt"
        elif ! grep -q "$pattern" "$log"; then
            overall=1
            printf 'INVALID_NEGATIVE %s: missing %s\n' "$name" "$pattern"
            printf 'INVALID_NEGATIVE %s: missing %s\n' "$name" "$pattern" >> "$ROOT/results/summary.txt"
        elif ! grep -q "RESULT_XML tests=1 failures=1 errors=0 skipped=0 requested=1" "$log"; then
            overall=1
            printf 'INVALID_NEGATIVE %s: unexpected results XML totals\n' "$name"
            printf 'INVALID_NEGATIVE %s: unexpected results XML totals\n' "$name" >> "$ROOT/results/summary.txt"
        else
            printf 'EXPECTED_NEGATIVE %s: matched %s\n' "$name" "$pattern"
            printf 'EXPECTED_NEGATIVE %s: matched %s\n' "$name" "$pattern" >> "$ROOT/results/summary.txt"
        fi
    fi
}

TESTS="test_held_start,test_early_pending,test_completion_back_to_back,test_wait_low_request,test_wait_low_drain_back_to_back,test_pending_overflow"

if [[ "$MODE" == "all" || "$MODE" == "positive" ]]; then
    run_one positive-pulse 0 none "$TESTS" positive ""
    run_one positive-level 1 none "$TESTS" positive ""
fi

if [[ "$MODE" == "all" || "$MODE" == "negative" ]]; then
    run_one bad-level-start 0 BAD_LEVEL_START test_held_start negative "unexpected_accept"
    run_one bad-done-repeat 1 BAD_DONE_REPEAT test_completion_back_to_back negative "done_not_single_cycle"
    run_one bad-drop-request 0 BAD_DROP_REQUEST test_completion_back_to_back negative "SCOREBOARD TIMEOUT"
fi

exit "$overall"
