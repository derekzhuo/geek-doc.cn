#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

CXX="${CXX:-g++}"
BUILD="$ROOT/build"
RESULTS="$ROOT/results"
CXXFLAGS=(-std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic -Isrc)
EXPECTED_TESTS=5
EXPECTED_COMBOS=72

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
    local obj="$BUILD/alloc_counter_$mode.o"
    local bin="$BUILD/test_2d_$mode"

    echo "===== BUILD tests $mode ====="
    echo "BUILD: $CXX ${CXXFLAGS[*]} $* -c src/alloc_counter.cpp"
    "$CXX" "${CXXFLAGS[@]}" "$@" -c src/alloc_counter.cpp -o "$obj"
    echo "BUILD: $CXX ${CXXFLAGS[*]} $* src/test_2d.cpp $obj"
    if ! "$CXX" "${CXXFLAGS[@]}" "$@" src/test_2d.cpp "$obj" -o "$bin"; then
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
    local obj="$BUILD/alloc_counter_bench.o"
    echo "===== BUILD bench ====="
    echo "BUILD: $CXX ${CXXFLAGS[*]} -c src/alloc_counter.cpp"
    "$CXX" "${CXXFLAGS[@]}" -c src/alloc_counter.cpp -o "$obj"
    echo "BUILD: $CXX ${CXXFLAGS[*]} src/bench_2d.cpp $obj"
    if ! "$CXX" "${CXXFLAGS[@]}" src/bench_2d.cpp "$obj" -o "$BUILD/bench_2d"; then
        echo "BUILD_FAILED mode=bench"
        return 1
    fi
    echo "BUILD_OK mode=bench"
    echo "===== RUN bench ====="
    set +e
    "$BUILD/bench_2d" 2>&1 | tee "$RESULTS/bench.log"
    local rc=${PIPESTATUS[0]}
    set -e
    return "$rc"
}

print_environment() {
    echo "COMMAND: bash run.sh"
    echo "===== ENVIRONMENT ====="
    date -u '+UTC %Y-%m-%dT%H:%M:%SZ'
    uname -srm
    "$CXX" --version | head -n 1
    ldd --version | head -n 1
    echo "nproc: $(nproc)"
    echo "CPU model: $(grep -m1 'model name' /proc/cpuinfo | sed 's/^[^:]*: //')"
    echo "PAGESIZE: $(getconf PAGESIZE)"
    local cache_line="CACHE:"
    local idx=0
    while [[ -r "/sys/devices/system/cpu/cpu0/cache/index$idx" ]]; do
        local level type size
        level="$(cat "/sys/devices/system/cpu/cpu0/cache/index$idx/level")"
        type="$(cat "/sys/devices/system/cpu/cpu0/cache/index$idx/type")"
        size="$(cat "/sys/devices/system/cpu/cpu0/cache/index$idx/size")"
        cache_line="$cache_line L$level-$type=$size"
        idx=$((idx + 1))
    done
    echo "$cache_line"
    echo "CXXFLAGS: -std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic"
    echo "ELEMENT: uint64_t (8 bytes)"
    echo "SHAPES: 512x512,2048x2048,4096x4096,512x8192,8192x512,65536x64"
    echo "LAYOUTS: flat_row,flat_col,static2d,ptr_inorder,ptr_pool,ptr_shuffled"
    echo "ORDERS: row_major,column_major"
    echo "BENCH: 6 shapes x 6 layouts x 2 orders = 72 combos; rounds 7 (4096x4096: 5); interleaved; sample ~30 ms (max 400 reps)"
}

run_all() {
    print_environment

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
        && grep -q "^BENCH_SUMMARY combos=$EXPECTED_COMBOS expected=$EXPECTED_COMBOS failures=0 verify=1$" \
            "$RESULTS/bench.log" \
        && ! grep -q 'verify=0' "$RESULTS/bench.log" \
        && ! grep -q 'ok=0' "$RESULTS/bench.log"; then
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
