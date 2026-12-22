#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

CC="${CC:-gcc}"
BUILD="$ROOT/build"
RESULTS="$ROOT/results"
CFLAGS=(-std=c11 -O2 -Wall -Wextra -Werror -Isrc)
EXPECTED_SUMMARY='TEST_SUMMARY tests=10 passed=10 failed=0 assertions=117 failures=0'

mkdir -p "$BUILD" "$RESULTS"

echo "COMMAND: bash run.sh"
echo "===== ENVIRONMENT ====="
date -u '+UTC %Y-%m-%dT%H:%M:%SZ'
uname -srm
"$CC" --version | head -1
echo "CFLAGS: -std=c11 -O2 -Wall -Wextra -Werror"
echo "SANITIZERS: address,undefined"

echo "===== FIXED_NATIVE ====="
echo "BUILD: $CC ${CFLAGS[*]} src/stack.c src/test_harness.c src/test_stack.c"
"$CC" "${CFLAGS[@]}" \
    src/stack.c src/test_harness.c src/test_stack.c \
    -o "$BUILD/stack_tests"

set +e
"$BUILD/stack_tests" 2>&1 | tee "$RESULTS/fixed-native.log"
fixed_rc=${PIPESTATUS[0]}
set -e

fixed_ok=0
if [[ "$fixed_rc" -eq 0 ]] \
    && grep -qFx "$EXPECTED_SUMMARY" "$RESULTS/fixed-native.log" \
    && grep -q '^RESULT=PASSED$' "$RESULTS/fixed-native.log"; then
    fixed_ok=1
    echo "FIXED_NATIVE: PASS rc=0 tests=10 assertions=117 failures=0"
else
    echo "FIXED_NATIVE: FAIL rc=$fixed_rc missing_expected_summary_or_result"
fi

echo "===== FIXED_ASAN_UBSAN ====="
echo "BUILD: $CC ${CFLAGS[*]} -g -fno-omit-frame-pointer -fsanitize=address,undefined"
"$CC" "${CFLAGS[@]}" -g -fno-omit-frame-pointer \
    -fsanitize=address,undefined \
    src/stack.c src/test_harness.c src/test_stack.c \
    -o "$BUILD/stack_tests_sanitize"

set +e
ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
    "$BUILD/stack_tests_sanitize" 2>&1 | tee "$RESULTS/fixed-asan-ubsan.log"
sanitize_rc=${PIPESTATUS[0]}
set -e

sanitizer_clean=0
if [[ "$sanitize_rc" -eq 0 ]] \
    && grep -qFx "$EXPECTED_SUMMARY" "$RESULTS/fixed-asan-ubsan.log" \
    && grep -q '^RESULT=PASSED$' "$RESULTS/fixed-asan-ubsan.log" \
    && ! grep -Eq 'AddressSanitizer|LeakSanitizer|UndefinedBehaviorSanitizer|runtime error:' \
        "$RESULTS/fixed-asan-ubsan.log"; then
    sanitizer_clean=1
    echo "FIXED_ASAN_UBSAN: CLEAN rc=0 tests=10 assertions=117 failures=0 no_report=asan,ubsan,lsan"
else
    echo "FIXED_ASAN_UBSAN: FAIL rc=$sanitize_rc missing_expected_summary_or_sanitizer_report"
fi

# 只截取目标用例从 FAIL 行到对应 END 行的连续输出，避免跨失败块拼凑证据。
extract_failure_block() {
    local log_file=$1
    local expected_test=$2

    awk -v test="$expected_test" '
        $0 == "FAIL " test { in_block = 1; print; next }
        in_block && index($0, "  END " test " ") == 1 { print; exit }
        in_block && ($0 ~ /^FAIL / || $0 ~ /^PASS / || $0 ~ /^TEST_SUMMARY/) { exit }
        in_block { print }
    ' "$log_file"
}

# 字段：名称 | 实现文件 | 目标用例 | 精确测试源码行 | 预期实际值 | 预期期望值。
variant_specs=(
    "premature-full|stack_premature_full|test_push_to_capacity|61|actual:   stack_push(&s, 40) = -2|expected: STACK_OK = 0"
    "pop-no-decrement|stack_pop_no_dec|test_lifo_pop_until_empty|112|actual:   stack_size(&s) = 3|expected: 2"
    "top-first|stack_top_first|test_top_reflects_latest|208|actual:   value = 5|expected: 6"
)

negative_matched=0
for spec in "${variant_specs[@]}"; do
    IFS='|' read -r variant source expected_test source_line \
        actual_evidence expected_evidence <<< "$spec"

    echo "===== DEFECT_$variant ====="
    echo "BUILD: $CC ${CFLAGS[*]} variants/$source.c src/test_harness.c src/test_stack.c"
    "$CC" "${CFLAGS[@]}" \
        "variants/$source.c" src/test_harness.c src/test_stack.c \
        -o "$BUILD/stack_tests_$variant"

    set +e
    "$BUILD/stack_tests_$variant" > "$RESULTS/variant-$variant.log" 2>&1
    variant_rc=$?
    set -e
    cat "$RESULTS/variant-$variant.log"

    failure_block="$(extract_failure_block \
        "$RESULTS/variant-$variant.log" "$expected_test")"

    detected=0
    if [[ "$variant_rc" -ne 0 ]] \
        && grep -q '^RESULT=FAILED$' "$RESULTS/variant-$variant.log" \
        && grep -q "^FAIL $expected_test$" <<< "$failure_block" \
        && grep -Eq "src/test_stack\.c:${source_line}: (CHECK_INT|REQUIRE_INT)" \
            <<< "$failure_block" \
        && grep -qF "$actual_evidence" <<< "$failure_block" \
        && grep -qF "$expected_evidence" <<< "$failure_block"; then
        detected=1
        ((negative_matched += 1))
    fi

    if [[ "$detected" -eq 1 ]]; then
        echo "NEGATIVE_CONTROL variant=$variant expected_test=$expected_test line=$source_line rc=$variant_rc detected=yes scope=same_failure_block"
    else
        echo "NEGATIVE_CONTROL variant=$variant expected_test=$expected_test line=$source_line rc=$variant_rc detected=no"
    fi
done

echo "===== RUN_SUMMARY ====="
echo "FIXED_NATIVE_RC=$fixed_rc SUMMARY_VERIFIED=$fixed_ok"
echo "FIXED_ASAN_UBSAN_RC=$sanitize_rc CLEAN=$sanitizer_clean"
echo "NEGATIVE_CONTROLS_EXPECTED=3 MATCHED=$negative_matched"

if [[ "$fixed_ok" -eq 1 && "$sanitizer_clean" -eq 1 && "$negative_matched" -eq 3 ]]; then
    echo "RUN_RESULT=PASS"
    exit 0
fi

echo "RUN_RESULT=FAIL"
exit 1
