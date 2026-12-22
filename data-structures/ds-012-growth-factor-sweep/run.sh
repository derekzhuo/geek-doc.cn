#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

CC="${CC:-gcc}"
BUILD="$ROOT/build"
RESULTS="$ROOT/results"
CFLAGS=(-std=c11 -O2 -Wall -Wextra -Werror -Wpedantic -Isrc)

mkdir -p "$BUILD" "$RESULTS"

run_all() {
    echo "COMMAND: bash run.sh"
    echo "===== ENVIRONMENT ====="
    date -u '+UTC %Y-%m-%dT%H:%M:%SZ'
    uname -srm
    "$CC" --version | head -n 1
    echo "CFLAGS: -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic"
    echo "ELEMENT: uint64_t (8 bytes)"
    echo "INITIAL_CAPACITY: 8 slots; initial malloc excluded from growth_count"
    echo "N=1000000 ROUNDS=5 PHASE_START=100000"

    echo "===== BUILD_NATIVE ====="
    "$CC" "${CFLAGS[@]}" src/growth_array.c src/main.c \
        -o "$BUILD/growth_sweep"

    echo "===== SWEEP_NATIVE ====="
    "$BUILD/growth_sweep" \
        --n 1000000 --rounds 5 --initial 8 --phase-start 100000 \
        --results-dir "$RESULTS"

    echo "===== BUILD_SANITIZE ====="
    "$CC" "${CFLAGS[@]}" -g -fno-omit-frame-pointer \
        -fsanitize=address,undefined src/growth_array.c src/main.c \
        -o "$BUILD/growth_sweep_sanitize"

    echo "===== SELF_TEST_SANITIZE ====="
    ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
    UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
        "$BUILD/growth_sweep_sanitize" --self-test

    echo "===== CSV_CHECK ====="
    local round_rows
    local phase_rows
    local event_rows
    round_rows=$(($(wc -l < "$RESULTS/rounds.csv") - 1))
    phase_rows=$(($(wc -l < "$RESULTS/phase-summary.csv") - 1))
    event_rows=$(($(wc -l < "$RESULTS/growth-events.csv") - 1))
    echo "round_rows=$round_rows phase_rows=$phase_rows event_rows=$event_rows"
    if [[ "$round_rows" -ne 15 || "$phase_rows" -ne 15 ]]; then
        echo "CSV_CHECK=FAIL"
        return 1
    fi
    echo "CSV_CHECK=PASS"
    echo "===== FACTOR_SUMMARY ====="
    awk -F, 'NR > 1 {
        printf "factor=%s rounds=%s growth_mean=%s moved_mean=%s final_capacity_mean=%s unused_mean=%s\n", \
            $1, $2, $6, $9, $12, $15
    }' "$RESULTS/summary.csv"
    echo "RUN_SH_RESULT=PASS"
}

run_all 2>&1 | tee "$RESULTS/run.log"
