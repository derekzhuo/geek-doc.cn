#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

CXX="${CXX:-g++}"
BUILD="$ROOT/build"
RESULTS="$ROOT/results"
CXXFLAGS=(-std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic -Isrc)
EXPECTED_TESTS=5

mkdir -p "$BUILD" "$RESULTS"

verify_tests() {
    local log_file=$1
    grep -q "^TEST_SUMMARY tests=$EXPECTED_TESTS passed=$EXPECTED_TESTS failed=0 assertions=[0-9]* failures=0$" \
        "$log_file" && grep -q '^RESULT=PASSED$' "$log_file"
}

build_and_run_tests() {
    local mode=$1
    local output=$2
    shift 2
    local obj="$BUILD/small_vec_$mode.o"
    local bin="$BUILD/test_$mode"

    echo "===== BUILD tests $mode ====="
    echo "BUILD: $CXX ${CXXFLAGS[*]} $* -c src/small_vec.cpp"
    "$CXX" "${CXXFLAGS[@]}" "$@" -c src/small_vec.cpp -o "$obj"
    echo "BUILD: $CXX ${CXXFLAGS[*]} $* src/test_small_vec.cpp $obj"
    if ! "$CXX" "${CXXFLAGS[@]}" "$@" src/test_small_vec.cpp "$obj" -o "$bin"; then
        echo "BUILD_FAILED mode=$mode"
        return 1
    fi
    echo "BUILD_OK mode=$mode"
    echo "===== RUN tests ($mode) ====="
    set +e
    if [[ "$mode" == "sanitize" ]]; then
        ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
        UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
            "$bin" 2>&1 | tee "$output"
    else
        "$bin" 2>&1 | tee "$output"
    fi
    local rc=${PIPESTATUS[0]}
    set -e
    return "$rc"
}

build_and_run_bench() {
    echo "===== BUILD bench ====="
    echo "BUILD: $CXX ${CXXFLAGS[*]} src/bench_small_vec.cpp $BUILD/small_vec_native.o"
    if ! "$CXX" "${CXXFLAGS[@]}" src/bench_small_vec.cpp "$BUILD/small_vec_native.o" \
        -o "$BUILD/bench_native"; then
        echo "BUILD_FAILED mode=bench"
        return 1
    fi
    echo "BUILD_OK mode=bench"
    echo "===== RUN bench ====="
    set +e
    "$BUILD/bench_native" 2>&1 | tee "$RESULTS/bench.log"
    local rc=${PIPESTATUS[0]}
    set -e
    return "$rc"
}

run_all() {
    echo "COMMAND: bash run.sh"
    echo "===== ENVIRONMENT ====="
    date -u '+UTC %Y-%m-%dT%H:%M:%SZ'
    uname -srm
    "$CXX" --version | head -n 1
    ldd --version | head -n 1
    echo "CXXFLAGS: -std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic"
    echo "ELEMENT: uint64_t (8 bytes)"
    echo "THRESHOLDS: inline elements 0,2,4,8,16 (inline bytes 0,16,32,64,128)"
    echo "PAYLOADS: elements 1,2,4,8,12,16 (payload bytes 8,16,32,64,96,128)"
    echo "BENCH: 7 rounds x 200000 lifecycles per combo, warmup 20000"

    set +e
    build_and_run_tests native "$RESULTS/native.log"
    local native_rc=$?
    build_and_run_bench
    local bench_rc=$?
    build_and_run_tests sanitize "$RESULTS/sanitize.log" \
        -g -fno-omit-frame-pointer -fsanitize=address,undefined
    local sanitize_rc=$?
    set -e

    local native_ok=0
    if [[ "$native_rc" -eq 0 ]] && verify_tests "$RESULTS/native.log"; then
        native_ok=1
    fi
    local bench_ok=0
    if [[ "$bench_rc" -eq 0 ]] \
        && grep -q '^BENCH_DONE$' "$RESULTS/bench.log" \
        && grep -q '^BENCH_SUMMARY combos=30 stdvec_combos=6 failures=0 verify=1$' "$RESULTS/bench.log" \
        && ! grep -q 'verify=0' "$RESULTS/bench.log" \
        && ! grep -q '^CHECK_FAIL' "$RESULTS/bench.log"; then
        bench_ok=1
    fi
    local sanitize_ok=0
    if [[ "$sanitize_rc" -eq 0 ]] \
        && verify_tests "$RESULTS/sanitize.log" \
        && ! grep -Eq 'AddressSanitizer|LeakSanitizer|UndefinedBehaviorSanitizer|runtime error:' \
            "$RESULTS/sanitize.log"; then
        sanitize_ok=1
    fi

    echo "===== RUN_SUMMARY ====="
    echo "NATIVE_RC=$native_rc VERIFIED=$native_ok"
    echo "BENCH_RC=$bench_rc VERIFIED=$bench_ok"
    echo "SANITIZE_RC=$sanitize_rc CLEAN=$sanitize_ok"
    if [[ "$native_ok" -eq 1 && "$bench_ok" -eq 1 && "$sanitize_ok" -eq 1 ]]; then
        echo "RUN_RESULT=PASS"
        return 0
    fi
    echo "RUN_RESULT=FAIL"
    return 1
}

set +e
run_all 2>&1 | tee "$RESULTS/run1.log"
rc=${PIPESTATUS[0]}
set -e
exit "$rc"
