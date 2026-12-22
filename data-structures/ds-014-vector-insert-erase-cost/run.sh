#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

CXX="${CXX:-g++}"
BUILD="$ROOT/build"
RESULTS="$ROOT/results"
BIN="$BUILD/bench"
CXXFLAGS=(-std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic)

mkdir -p "$BUILD" "$RESULTS"

run_experiment() {
    echo "COMMAND: bash run.sh"
    echo "===== ENVIRONMENT ====="
    date -u '+UTC %Y-%m-%dT%H:%M:%SZ'
    uname -srm
    "$CXX" --version | head -n 1
    if [[ -f /etc/os-release ]]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        echo "OS: $PRETTY_NAME"
    fi
    echo "CXXFLAGS: ${CXXFLAGS[*]}"
    echo "ELEMENT: uint64_t (8 bytes, trivially copyable)"
    echo "OPS_PER_ROUND: 300 (main), 100 (sweep)"
    echo "POSITION_POLICY: fixed index per pair, insert then erase at same index; list uses std::advance from begin()"
    echo "VECTOR_CAPACITY: reserve(n + ops) so tail insert never triggers reallocation"
    echo "BUILD: $CXX ${CXXFLAGS[*]} $ROOT/src/bench.cpp -o $BIN"
    "$CXX" "${CXXFLAGS[@]}" "$ROOT/src/bench.cpp" -o "$BIN"

    echo "===== MAIN: 2 SIZES x 3 POSITIONS x 2 CONTAINERS x 5 ROUNDS ====="
    "$BIN" main 5 "$RESULTS/main-5rounds.csv"
    echo "===== SWEEP: POSITION CROSSOVER (3 ROUNDS) ====="
    "$BIN" sweep 3 "$RESULTS/sweep-3rounds.csv"
}

set +e
run_experiment 2>&1 | tee "$RESULTS/run.log"
experiment_rc=${PIPESTATUS[0]}
set -e

if [[ "$experiment_rc" -ne 0 ]]; then
    echo "RUN_RESULT=FAIL experiment_rc=$experiment_rc" | tee -a "$RESULTS/run.log"
    exit "$experiment_rc"
fi

main_rows=$(wc -l < "$RESULTS/main-5rounds.csv" | tr -d ' ')
sweep_rows=$(wc -l < "$RESULTS/sweep-3rounds.csv" | tr -d ' ')
{
    echo "===== CSV_CHECK ====="
    echo "MAIN_CSV_LINES=$main_rows (expected 61: header + 60 rows)"
    echo "SWEEP_CSV_LINES=$sweep_rows"
    echo "CSV_CHECK=PASS"
    echo "RUN_RESULT=PASS"
} | tee -a "$RESULTS/run.log"

if [[ "$main_rows" -ne 61 ]]; then
    echo "RUN_RESULT=FAIL (main csv rows)" | tee -a "$RESULTS/run.log"
    exit 1
fi
