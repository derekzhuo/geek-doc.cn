#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

CC="${CC:-gcc}"
BUILD="$ROOT/build"
RESULTS="$ROOT/results"
CFLAGS=(-std=c11 -O2 -Wall -Wextra -Werror -Wpedantic -Isrc)
EXPECTED_TESTS=12
EXPECTED_ASSERTIONS=5214

mkdir -p "$BUILD" "$RESULTS"

echo "COMMAND: bash run.sh"
echo "===== ENVIRONMENT ====="
date -u '+UTC %Y-%m-%dT%H:%M:%SZ'
uname -srm
"$CC" --version | head -n 1
echo "CFLAGS: -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic"
echo "SANITIZERS: address,undefined,leak"

build_and_run() {
    local mode=$1
    local output=$2
    shift 2

    echo "===== $mode ====="
    echo "BUILD: $CC ${CFLAGS[*]} $* src/int_array.c src/test_int_array.c"
    if ! "$CC" "${CFLAGS[@]}" "$@" \
        src/int_array.c src/test_int_array.c \
        -o "$BUILD/int_array_tests_$mode"; then
        echo "BUILD_FAILED mode=$mode"
        return 1
    fi

    set +e
    if [[ "$mode" == "sanitize" ]]; then
        ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
        UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
            "$BUILD/int_array_tests_$mode" 2>&1 | tee "$output"
    else
        "$BUILD/int_array_tests_$mode" 2>&1 | tee "$output"
    fi
    local rc=${PIPESTATUS[0]}
    set -e
    return "$rc"
}

set +e
build_and_run native "$RESULTS/native.log"
native_rc=$?
build_and_run sanitize "$RESULTS/sanitize.log" \
    -g -fno-omit-frame-pointer -fsanitize=address,undefined
sanitize_rc=$?
set -e

verify_log() {
    local log_file=$1
    grep -q "^TEST_SUMMARY tests=$EXPECTED_TESTS passed=$EXPECTED_TESTS failed=0 assertions=$EXPECTED_ASSERTIONS failures=0$" \
        "$log_file" \
        && grep -q '^RESULT=PASSED$' "$log_file"
}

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
    exit 0
fi

echo "RUN_RESULT=FAIL"
exit 1
