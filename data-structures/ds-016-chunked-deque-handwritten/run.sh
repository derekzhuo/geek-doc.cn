#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

CC="${CC:-gcc}"
CXX="${CXX:-g++}"
BUILD="$ROOT/build"
RESULTS="$ROOT/results"
CFLAGS=(-std=c11 -O2 -Wall -Wextra -Werror -Wpedantic -Isrc)
CXXFLAGS=(-std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic -Isrc)
EXPECTED_TESTS=6
EXPECTED_BENCH_DONE=1

mkdir -p "$BUILD" "$RESULTS"

build_and_run_tests() {
    local mode=$1
    local output=$2
    shift 2
    local obj="$BUILD/chunked_deque_$mode.o"
    local bin="$BUILD/test_$mode"

    echo "===== BUILD $mode ====="
    echo "BUILD: $CC ${CFLAGS[*]} $* -c src/chunked_deque.c"
    "$CC" "${CFLAGS[@]}" "$@" -c src/chunked_deque.c -o "$obj"
    echo "BUILD: $CXX ${CXXFLAGS[*]} $* src/test_chunked_deque.cpp $obj"
    if ! "$CXX" "${CXXFLAGS[@]}" "$@" src/test_chunked_deque.cpp "$obj" -o "$bin"; then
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

verify_tests() {
    local log_file=$1
    grep -q "^TEST_SUMMARY tests=$EXPECTED_TESTS passed=$EXPECTED_TESTS failed=0 assertions=[0-9]* failures=0$" \
        "$log_file" && grep -q '^RESULT=PASSED$' "$log_file"
}

build_and_run_bench() {
    echo "===== BUILD bench ====="
    echo "BUILD: $CXX ${CXXFLAGS[*]} src/bench_chunked_deque.cpp $BUILD/chunked_deque_native.o"
    if ! "$CXX" "${CXXFLAGS[@]}" src/bench_chunked_deque.cpp "$BUILD/chunked_deque_native.o" \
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
    "$CC" --version | head -n 1
    "$CXX" --version | head -n 1
    echo "CFLAGS: -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic"
    echo "CXXFLAGS: -std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic"
    echo "CHUNK_SIZE: 256 elements (2048 bytes per chunk)"
    echo "SANITIZERS: address,undefined"

    set +e
    build_and_run_tests native "$RESULTS/native.log"
    native_rc=$?
    build_and_run_bench
    bench_rc=$?
    build_and_run_tests sanitize "$RESULTS/sanitize.log" \
        -g -fno-omit-frame-pointer -fsanitize=address,undefined
    sanitize_rc=$?
    set -e

    native_ok=0
    if [[ "$native_rc" -eq 0 ]] && verify_tests "$RESULTS/native.log"; then
        native_ok=1
    fi
    bench_ok=0
    if [[ "$bench_rc" -eq 0 ]] \
        && grep -q '^BENCH_DONE$' "$RESULTS/bench.log" \
        && ! grep -q '^CHECKSUM_MISMATCH' "$RESULTS/bench.log"; then
        bench_ok=1
    fi
    sanitize_ok=0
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
