#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/first-debug-loop"
BIN="$CTX/first_debug_loop"
SRC="src/first_debug_loop.c"
EXPECTED_CFLAGS="-g -O0 -Wall -Wextra -fno-omit-frame-pointer"
export CC="${CC:-gcc}"

printf '$ bash scripts/run-first-debug-loop.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release

rm -rf "$CTX"
mkdir -p "$CTX"
rm -f "$BIN"
make first-debug-loop-bin CFLAGS="$EXPECTED_CFLAGS" || exit 1

OBSERVE_LINE=$(grep -n 'CALC_OBSERVE left=' "$SRC" | head -n 1 | cut -d: -f1)
if [[ -z "$OBSERVE_LINE" ]]; then
    echo "ASSERT_FAILED source_line_marker missing=$SRC"
    exit 1
fi
printf 'SOURCE_OBSERVE_LINE=%s\n' "$OBSERVE_LINE"
nl -ba "$SRC"

OUT="$CTX/first-loop.out"
printf '\n$ gdb -q -nx -batch %q' "$BIN"
printf ' %q' \
    -ex 'set pagination off' \
    -ex 'set trace-commands on' \
    -ex "break calculate_result" \
    -ex "break $SRC:$OBSERVE_LINE" \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'backtrace' \
    -ex 'info args' \
    -ex 'print left' \
    -ex 'print right' \
    -ex 'print caller_token' \
    -ex 'frame 1' \
    -ex 'print caller_token' \
    -ex 'info locals' \
    -ex 'frame 0' \
    -ex 'continue' \
    -ex 'backtrace' \
    -ex 'info args' \
    -ex 'info locals' \
    -ex 'print bias' \
    -ex 'print sum' \
    -ex 'continue' \
    -ex 'backtrace' \
    -ex 'info breakpoints'
printf '\n'

gdb -q -nx -batch "$BIN" \
    -ex 'set pagination off' \
    -ex 'set trace-commands on' \
    -ex 'break calculate_result' \
    -ex "break $SRC:$OBSERVE_LINE" \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'backtrace' \
    -ex 'info args' \
    -ex 'print left' \
    -ex 'print right' \
    -ex 'print caller_token' \
    -ex 'frame 1' \
    -ex 'print caller_token' \
    -ex 'info locals' \
    -ex 'frame 0' \
    -ex 'continue' \
    -ex 'backtrace' \
    -ex 'info args' \
    -ex 'info locals' \
    -ex 'print bias' \
    -ex 'print sum' \
    -ex 'continue' \
    -ex 'backtrace' \
    -ex 'info breakpoints' 2>&1 | tee "$OUT"
GDB_RC=${PIPESTATUS[0]}
printf '[gdb_exit=%d]\n' "$GDB_RC"

FAILURES=0
assert_contains() {
    local pattern="$1"
    if ! grep -Eq "$pattern" "$OUT"; then
        echo "ASSERT_FAILED missing_regex=$pattern"
        FAILURES=$((FAILURES + 1))
        return
    fi
    printf 'ASSERT_OK contains=%s\n' "$pattern"
}

assert_fixed() {
    local text="$1"
    if ! grep -Fq -- "$text" "$OUT"; then
        echo "ASSERT_FAILED missing_text=$text"
        FAILURES=$((FAILURES + 1))
        return
    fi
    printf 'ASSERT_OK fixed=%s\n' "$text"
}

assert_count() {
    local pattern="$1"
    local expected="$2"
    local actual
    actual=$(grep -Ec "$pattern" "$OUT" || true)
    if [[ "$actual" != "$expected" ]]; then
        echo "ASSERT_FAILED count pattern=$pattern expected=$expected actual=$actual"
        FAILURES=$((FAILURES + 1))
        return
    fi
    printf 'ASSERT_OK count=%s value=%s\n' "$expected" "$pattern"
}

assert_order() {
    local first="$1"
    local second="$2"
    local first_line second_line
    first_line=$(grep -n -m1 -E "$first" "$OUT" | cut -d: -f1)
    second_line=$(grep -n -m1 -E "$second" "$OUT" | cut -d: -f1)
    if [[ -z "$first_line" || -z "$second_line" || "$first_line" -ge "$second_line" ]]; then
        echo "ASSERT_FAILED order first=$first second=$second lines=$first_line,$second_line"
        FAILURES=$((FAILURES + 1))
        return
    fi
    printf 'ASSERT_OK order=%s@%s before %s@%s\n' \
        "$first" "$first_line" "$second" "$second_line"
}

assert_caller_frame_sequence() {
    local frame_line stack_line print_line value_line
    frame_line=$(grep -n -m1 -Fx '+frame 1' "$OUT" | cut -d: -f1)
    stack_line=$(awk -v after="$frame_line" \
        'NR > after && /^#1  .*run_case \(input=11\)/ { print NR; exit }' "$OUT")
    print_line=$(awk -v after="$stack_line" \
        'NR > after && /^\+print caller_token$/ { print NR; exit }' "$OUT")
    value_line=$(awk -v after="$print_line" \
        'NR > after && /^\$[0-9]+ = 41$/ { print NR; exit }' "$OUT")
    if [[ -z "$frame_line" || -z "$stack_line" || -z "$print_line" || -z "$value_line" ]]; then
        echo "ASSERT_FAILED caller_frame_sequence frame=$frame_line stack=$stack_line print=$print_line value=$value_line"
        FAILURES=$((FAILURES + 1))
        return
    fi
    printf 'ASSERT_OK caller_frame_sequence frame@%s stack@%s print@%s value@%s\n' \
        "$frame_line" "$stack_line" "$print_line" "$value_line"
}

assert_breakpoint_hit_count() {
    local number="$1"
    local expected="$2"
    local actual
    actual=$(awk -v bp="$number" '
        /^[0-9]+[[:space:]]+breakpoint[[:space:]]/ { current=$1 }
        /^[[:space:]]+breakpoint already hit / && current == bp { count++ }
        END { print count + 0 }
    ' "$OUT")
    if [[ "$actual" != "$expected" ]]; then
        echo "ASSERT_FAILED breakpoint_hit bp=$number expected=$expected actual=$actual"
        FAILURES=$((FAILURES + 1))
        return
    fi
    printf 'ASSERT_OK breakpoint_hit bp=%s count=%s\n' "$number" "$actual"
}

assert_contains 'Breakpoint 1 at .*first_debug_loop\.c, line [0-9]+\.'
assert_contains "Breakpoint 2 at .*first_debug_loop\\.c, line $OBSERVE_LINE\\."
assert_contains 'Breakpoint 1, calculate_result \(left=11, right=3\)'
assert_contains '#0  calculate_result \(left=11, right=3\)'
assert_contains '#1  .*run_case \(input=11\)'
assert_contains '#2  .*main \(\)'
assert_contains 'No symbol "caller_token" in current context\.'
assert_contains '\$[0-9]+ = 41'
assert_contains 'caller_token = 41'
assert_contains "Breakpoint 2, calculate_result \\(left=11, right=3\\) at .*:$OBSERVE_LINE"
assert_contains 'bias = 7'
assert_contains 'sum = 21'
assert_contains '\$[0-9]+ = 21'
assert_fixed 'CALC_OBSERVE left=11 right=3 bias=7 sum=21'
assert_fixed 'CASE_DONE input=11 subtotal=21 total=62 caller_token=41'
assert_fixed 'FIRST_LOOP_DONE input=11 result=62'
assert_contains '\[Inferior 1 \(process [0-9]+\) exited normally\]'
assert_count '^\+run$' 1
assert_count '^\+continue$' 2
assert_count '^CALC_OBSERVE ' 1
assert_count '^CASE_DONE ' 1
assert_count '^FIRST_LOOP_DONE ' 1
assert_count 'breakpoint already hit 1 time' 2
assert_breakpoint_hit_count 1 1
assert_breakpoint_hit_count 2 1
assert_count 'No stack\.' 1
assert_order 'Breakpoint 1, calculate_result' 'No symbol "caller_token" in current context'
assert_order 'No symbol "caller_token" in current context' '\$[0-9]+ = 41'
assert_caller_frame_sequence
assert_order 'Breakpoint 2, calculate_result' 'CALC_OBSERVE left=11'
assert_order 'CALC_OBSERVE left=11' 'CASE_DONE input=11'
assert_order 'CASE_DONE input=11' 'FIRST_LOOP_DONE input=11 result=62'
assert_order 'FIRST_LOOP_DONE input=11 result=62' 'exited normally'
assert_order 'exited normally' 'No stack\.'

printf 'ASSERT_OK gdb_completed gdb_exit=%d\n' "$GDB_RC"
if [[ "$GDB_RC" -ne 0 ]]; then
    echo 'ASSERT_FAILED gdb_exit expected=0'
    FAILURES=$((FAILURES + 1))
fi
if [[ "$FAILURES" -ne 0 ]]; then
    printf 'FIRST_DEBUG_LOOP_FAILED failures=%d\n' "$FAILURES"
    exit 1
fi

date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf 'ALL_FIRST_DEBUG_LOOP_ASSERTIONS_PASSED\n'
printf 'SUMMARY function_breakpoint=ok source_line_breakpoint=%s stop_frames=3 caller_frame=1 locals=left,right,bias,sum continue_count=2 final_result=62 exit=0 negative_wrong_frame=ok negative_no_stack_after_exit=ok\n' "$OBSERVE_LINE"
