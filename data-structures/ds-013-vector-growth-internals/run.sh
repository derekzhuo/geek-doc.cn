#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

CXX="${CXX:-g++}"
BUILD="$ROOT/build"
RESULTS="$ROOT/results"
BINARY="$BUILD/vector_probe"
SANITIZE_BINARY="$BUILD/vector_probe_sanitize"
CXXFLAGS=(-std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic)

mkdir -p "$BUILD" "$RESULTS"

run_experiment() {
    echo "COMMAND: bash run.sh"
    echo "===== ENVIRONMENT ====="
    date -u '+UTC %Y-%m-%dT%H:%M:%SZ'
    uname -srm
    "$CXX" --version | head -n 1
    if [[ -f /etc/os-release ]]; then
        . /etc/os-release
        echo "OS: $PRETTY_NAME"
    fi
    echo "CXXFLAGS: ${CXXFLAGS[*]}"
    for header in \
        /usr/include/c++/13/bits/stl_vector.h \
        /usr/include/c++/13/bits/vector.tcc \
        /usr/include/c++/13/bits/stl_uninitialized.h \
        /usr/include/c++/13/bits/move.h; do
        if [[ -f "$header" ]]; then
            sha256sum "$header"
        fi
    done

    compile() {
        local output="$1"
        shift
        local temporary="${output}.new"
        rm -f "$temporary"
        echo "BUILD: $CXX $* $ROOT/src/vector_probe.cpp -o $output"
        if ! "$CXX" "$@" "$ROOT/src/vector_probe.cpp" -o "$temporary"; then
            echo "BUILD_FAILED output=$output"
            rm -f "$temporary"
            exit 1
        fi
        mv "$temporary" "$output"
    }

    echo "===== NATIVE BUILD AND RUN ====="
    rm -f "$BINARY"
    compile "$BINARY" "${CXXFLAGS[@]}"
    [[ -x "$BINARY" ]] || { echo "MISSING_NEW_BINARY"; exit 1; }

    "$BINARY" int "$RESULTS/int-growth.csv"
    "$BINARY" layout
    "$BINARY" values
    "$BINARY" exceptions

    echo "===== SANITIZER BUILD AND RUN ====="
    rm -f "$SANITIZE_BINARY"
    compile "$SANITIZE_BINARY" "${CXXFLAGS[@]}" \
        -O1 -g -fno-omit-frame-pointer -fsanitize=address,undefined
    [[ -x "$SANITIZE_BINARY" ]] || { echo "MISSING_SANITIZE_BINARY"; exit 1; }

    export ASAN_OPTIONS=detect_leaks=1:halt_on_error=1
    export UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1
    "$SANITIZE_BINARY" int "$BUILD/sanitize-int-growth.csv"
    "$SANITIZE_BINARY" layout
    "$SANITIZE_BINARY" values
    "$SANITIZE_BINARY" exceptions
}

set +e
run_experiment 2>&1 | tee "$RESULTS/run.log"
experiment_rc=${PIPESTATUS[0]}
set -e

if [[ "$experiment_rc" -ne 0 ]]; then
    echo "RUN_RESULT=FAIL experiment_rc=$experiment_rc" | tee -a "$RESULTS/run.log"
    exit "$experiment_rc"
fi

if grep -Eq 'ERROR: (AddressSanitizer|LeakSanitizer|UndefinedBehaviorSanitizer)|runtime error:' "$RESULTS/run.log"; then
    echo "SANITIZER_REPORT_FOUND" | tee -a "$RESULTS/run.log"
    exit 1
fi

rows=$(wc -l < "$RESULTS/int-growth.csv" | tr -d ' ')
round_summaries=$(grep -c '^INT_ROUND ' "$RESULTS/run.log" || true)
copy_retry=$(grep -c '^COPY_RETRY ' "$RESULTS/run.log" || true)
move_state=$(grep -c '^MOVE_AFTER_THROW ' "$RESULTS/run.log" || true)

{
    echo "===== RUN_SUMMARY ====="
    echo "INT_CSV_LINES=$rows (expected 201: header + 5 rounds x 40 pushes)"
    echo "INT_ROUND_SUMMARIES=$round_summaries (expected 10: native + sanitizer)"
    echo "COPY_RETRY=$copy_retry (expected 2: native + sanitizer)"
    echo "MOVE_EXCEPTION_SCENARIOS=$move_state (expected 2: native + sanitizer)"
} | tee -a "$RESULTS/run.log"

if [[ "$rows" -ne 201 || "$round_summaries" -ne 10 || "$copy_retry" -ne 2 || "$move_state" -ne 2 ]]; then
    echo "RUN_RESULT=FAIL" | tee -a "$RESULTS/run.log"
    exit 1
fi

echo "SANITIZER_REPORTS=0" | tee -a "$RESULTS/run.log"
echo "RUN_RESULT=PASS" | tee -a "$RESULTS/run.log"
