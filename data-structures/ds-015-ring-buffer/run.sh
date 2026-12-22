#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

CC="${CC:-gcc}"
BUILD="$ROOT/build"
RESULTS="$ROOT/results"
CFLAGS=(-std=c11 -O2 -Wall -Wextra -Werror -Wpedantic -Isrc)
EXPECTED_TESTS=13
EXPECTED_ASSERTIONS=121286

mkdir -p "$BUILD" "$RESULTS"

build_and_run() {
    local mode=$1
    local output=$2
    shift 2

    echo "===== BUILD $mode ====="
    echo "BUILD: $CC ${CFLAGS[*]} $* src/ring_buffer.c src/test_ring_buffer.c"
    if ! "$CC" "${CFLAGS[@]}" "$@" \
        src/ring_buffer.c src/test_ring_buffer.c \
        -pthread -o "$BUILD/test_$mode"; then
        echo "BUILD_FAILED mode=$mode"
        return 1
    fi
    echo "BUILD_OK mode=$mode"
    echo "===== RUN $mode ====="

    set +e
    if [[ "$mode" == "sanitize" ]]; then
        ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
        UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
            "$BUILD/test_$mode" 2>&1 | tee "$output"
    else
        "$BUILD/test_$mode" 2>&1 | tee "$output"
    fi
    local rc=${PIPESTATUS[0]}
    set -e
    return "$rc"
}

verify_log() {
    local log_file=$1
    grep -q "^TEST_SUMMARY tests=$EXPECTED_TESTS passed=$EXPECTED_TESTS failed=0 assertions=$EXPECTED_ASSERTIONS failures=0$" \
        "$log_file" \
        && grep -q '^RESULT=PASSED$' "$log_file"
}

run_all() {
    echo "COMMAND: bash run.sh"
    echo "===== ENVIRONMENT ====="
    date -u '+UTC %Y-%m-%dT%H:%M:%SZ'
    uname -srm
    "$CC" --version | head -n 1
    echo "CFLAGS: -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic"
    echo "SANITIZERS: address,undefined"

    set +e
    build_and_run native "$RESULTS/native.log"
    native_rc=$?
    build_and_run sanitize "$RESULTS/sanitize.log" \
        -g -fno-omit-frame-pointer -fsanitize=address,undefined
    sanitize_rc=$?
    set -e

    native_ok=0
    if [[ "$native_rc" -eq 0 ]] && verify_log "$RESULTS/native.log"; then
        native_ok=1
    fi

    sanitize_ok=0
    if [[ "$sanitize_rc" -eq 0 ]] \
        && verify_log "$RESULTS/sanitize.log" \
        && ! grep -Eq 'AddressSanitizer|LeakSanitizer|UndefinedBehaviorSanitizer|runtime error:' \
            "$RESULTS/sanitize.log"; then
        sanitize_ok=1
    fi

    echo "===== RUN_SUMMARY ====="
    echo "NATIVE_RC=$native_rc VERIFIED=$native_ok"
    echo "SANITIZE_RC=$sanitize_rc CLEAN=$sanitize_ok"
    if [[ "$native_ok" -eq 1 && "$sanitize_ok" -eq 1 ]]; then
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
