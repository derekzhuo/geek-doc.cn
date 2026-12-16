#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/step-boundaries"
SCEN="$CTX/scenarios"
BIN="$CTX/step_boundaries"
SRC="src/step_boundaries.c"
EXPECTED_CFLAGS="-g -O0 -Wall -Wextra -fno-omit-frame-pointer"
export CC="${CC:-gcc}"

printf '$ bash scripts/run-step-boundaries.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release

rm -rf "$CTX"
mkdir -p "$SCEN"
rm -f "$BIN"
make step-boundaries-bin CFLAGS="$EXPECTED_CFLAGS" || exit 1

source_line() {
    local marker="$1"
    grep -n -F "$marker" "$SRC" | head -n 1 | cut -d: -f1
}

ENTRY_LINE=$(source_line 'int adjusted = input + 5;')
ENTER_PRINT_LINE=$(source_line 'printf("STEP_ENTER')
LOOP_PRINT_LINE=$(source_line 'printf("STEP_LOOP i=')
FOR_LINE=$(source_line 'for (int i = 0;')
LOOP_DONE_LINE=$(source_line 'printf("STEP_LOOP_DONE')
CALL_LINE=$(source_line 'value = enter_value(input);')
AFTER_CALL_LINE=$(source_line 'local += value;')
AFTER_ADD_LINE=$(source_line 'after = local + 1;')
MAIN_ENTRY_LINE=$(source_line 'int input = 10;')
MAIN_CALL_LINE=$(source_line 'result = run_case(input);')

for name in ENTRY_LINE ENTER_PRINT_LINE LOOP_PRINT_LINE FOR_LINE LOOP_DONE_LINE \
    CALL_LINE AFTER_CALL_LINE AFTER_ADD_LINE MAIN_ENTRY_LINE MAIN_CALL_LINE; do
    if [[ -z "${!name}" ]]; then
        echo "SOURCE_LINE_MISSING $name"
        exit 1
    fi
done

printf 'SOURCE_LINES entry=%s enter_print=%s loop_print=%s for=%s loop_done=%s call=%s after_call=%s after_add=%s main_entry=%s main_call=%s\n' \
    "$ENTRY_LINE" "$ENTER_PRINT_LINE" "$LOOP_PRINT_LINE" "$FOR_LINE" \
    "$LOOP_DONE_LINE" "$CALL_LINE" "$AFTER_CALL_LINE" "$AFTER_ADD_LINE" \
    "$MAIN_ENTRY_LINE" "$MAIN_CALL_LINE"
nl -ba "$SRC"

FAILURES=0
CHECKS=0

fail() {
    local message="$1"
    echo "ASSERT_FAILED $message"
    FAILURES=$((FAILURES + 1))
}

pass() {
    local message="$1"
    CHECKS=$((CHECKS + 1))
    printf 'ASSERT_OK %s\n' "$message"
}

run_gdb() {
    local name="$1"
    shift
    local out="$SCEN/$name.out"

    printf '\n===== SCENARIO %s =====\n' "$name"
    printf '$ gdb -q -nx -batch %q' "$BIN"
    printf ' %q' "$@"
    printf '\n'
    gdb -q -nx -batch "$BIN" "$@" 2>&1 | tee "$out"
    local rc=${PIPESTATUS[0]}
    printf '[gdb_exit=%d]\n' "$rc"
    printf '%s\n' "$rc" > "$SCEN/$name.rc"
    if [[ "$rc" -ne 0 ]]; then
        fail "$name gdb_exit expected=0 actual=$rc"
    else
        pass "$name gdb_exit=0"
    fi
}

assert_contains() {
    local name="$1"
    local pattern="$2"
    if grep -Eq "$pattern" "$SCEN/$name.out"; then
        pass "$name contains=$pattern"
    else
        fail "$name missing_regex=$pattern"
    fi
}

assert_fixed() {
    local name="$1"
    local text="$2"
    if grep -Fq -- "$text" "$SCEN/$name.out"; then
        pass "$name fixed=$text"
    else
        fail "$name missing_text=$text"
    fi
}

assert_count() {
    local name="$1"
    local pattern="$2"
    local expected="$3"
    local actual
    actual=$(grep -Ec "$pattern" "$SCEN/$name.out" || true)
    if [[ "$actual" == "$expected" ]]; then
        pass "$name count=$expected pattern=$pattern"
    else
        fail "$name count pattern=$pattern expected=$expected actual=$actual"
    fi
}

command_output() {
    local name="$1"
    local command="$2"
    local occurrence="$3"
    awk -v cmd="+$command" -v wanted="$occurrence" '
        ($0 == cmd || index($0, cmd " ") == 1) {
            seen++
            if (seen == wanted) { active = 1; next }
        }
        active && /^\+/ { exit }
        active { print }
    ' "$SCEN/$name.out"
}

assert_command_contains() {
    local name="$1"
    local command="$2"
    local occurrence="$3"
    local pattern="$4"
    local output
    output=$(command_output "$name" "$command" "$occurrence")
    if grep -Eq "$pattern" <<<"$output"; then
        pass "$name command=$command occurrence=$occurrence contains=$pattern"
    else
        fail "$name command=$command occurrence=$occurrence missing=$pattern output=$output"
    fi
}

assert_command_not_contains() {
    local name="$1"
    local command="$2"
    local occurrence="$3"
    local pattern="$4"
    local output
    output=$(command_output "$name" "$command" "$occurrence")
    if grep -Eq "$pattern" <<<"$output"; then
        fail "$name command=$command occurrence=$occurrence unexpected=$pattern output=$output"
    else
        pass "$name command=$command occurrence=$occurrence absent=$pattern"
    fi
}

assert_frame_after() {
    local name="$1"
    local command="$2"
    local occurrence="$3"
    local func="$4"
    local line="$5"
    local frame
    frame=$(awk -v cmd="+$command" -v wanted="$occurrence" '
        ($0 == cmd || index($0, cmd " ") == 1) {
            seen++
            if (seen == wanted) { command_seen = 1 }
        }
        command_seen && $0 == "+bt 1" { bt_seen = 1; next }
        command_seen && $0 == "+bt 2" { bt_seen = 1; next }
        bt_seen && /^\+/ { exit }
        bt_seen { print }
    ' "$SCEN/$name.out")
    if grep -Eq "#0[[:space:]].*${func} \\(.*\\) at .*:${line}([[:space:]]|$)" <<<"$frame"; then
        pass "$name stop_after=$command occurrence=$occurrence frame=$func line=$line"
        printf 'STOP_EVIDENCE %s %s\n' "$name" "$(grep -m1 -E "#0[[:space:]].*${func} \\(.*\\) at .*:${line}([[:space:]]|$)" <<<"$frame")"
    else
        fail "$name stop_after=$command occurrence=$occurrence expected=$func:$line actual=$frame"
    fi
}

assert_print_after() {
    local name="$1"
    local command="$2"
    local occurrence="$3"
    local expected="$4"
    local value
    value=$(awk -v cmd="+$command" -v wanted="$occurrence" '
        ($0 == cmd || index($0, cmd " ") == 1) {
            seen++
            if (seen == wanted) { active = 1; next }
        }
        active && /^\$[0-9]+ = / { print; exit }
        active && /^\+/ { exit }
    ' "$SCEN/$name.out")
    if grep -Eq "^\\\$[0-9]+ = ${expected}$" <<<"$value"; then
        pass "$name print_after=$command occurrence=$occurrence value=$expected"
    else
        fail "$name print_after=$command occurrence=$occurrence expected=$expected actual=$value"
    fi
}

assert_common_completion() {
    local name="$1"
    assert_fixed "$name" 'STEP_MAIN result=36 loop_total=3'
    assert_contains "$name" '\[Inferior 1 \(process [0-9]+\) exited normally\]'
    assert_count "$name" '^STEP_ENTER input=10 adjusted=15$' 1
    assert_count "$name" '^STEP_CASE input=10 value=15 local=35 after=36$' 1
    assert_count "$name" '^STEP_LOOP i=[012] total=[013]$' 3
    assert_count "$name" '^STEP_LOOP_DONE limit=3 total=3$' 1
}

COMMON_GDB=(-ex 'set pagination off' -ex 'set debuginfod enabled off' -ex 'set print finish on' -ex 'set trace-commands on')

printf '\n===== BUILT-IN COMMAND HELP =====\n'
gdb -q -nx -batch "$BIN" \
    -ex 'help step' -ex 'help next' -ex 'help finish' \
    -ex 'help until' -ex 'help advance' 2>&1 | tee "$SCEN/help.out"

run_gdb step-into "${COMMON_GDB[@]}" \
    -ex "break $SRC:$CALL_LINE" -ex run \
    -ex step -ex 'bt 2' -ex 'print input' -ex continue
assert_frame_after step-into step 1 enter_value "$ENTRY_LINE"
assert_print_after step-into 'print input' 1 10
assert_command_not_contains step-into step 1 '^STEP_ENTER '
assert_common_completion step-into

run_gdb next-over "${COMMON_GDB[@]}" \
    -ex "break $SRC:$CALL_LINE" -ex run \
    -ex next -ex 'bt 2' -ex 'print value' -ex 'print local' -ex continue
assert_frame_after next-over next 1 run_case "$AFTER_CALL_LINE"
assert_print_after next-over 'print value' 1 15
assert_print_after next-over 'print local' 1 20
assert_command_contains next-over next 1 '^STEP_ENTER input=10 adjusted=15$'
assert_common_completion next-over

run_gdb finish-return "${COMMON_GDB[@]}" \
    -ex 'break enter_value' -ex run \
    -ex finish -ex 'bt 2' \
    -ex next -ex 'bt 2' -ex 'print value' -ex continue
assert_frame_after finish-return finish 1 run_case "$CALL_LINE"
assert_command_contains finish-return finish 1 'Value returned is \$[0-9]+ = 15'
assert_frame_after finish-return next 1 run_case "$AFTER_CALL_LINE"
assert_print_after finish-return 'print value' 1 15
assert_common_completion finish-return

run_gdb until-loop "${COMMON_GDB[@]}" \
    -ex "break $SRC:$LOOP_PRINT_LINE" -ex run -ex 'delete 1' \
    -ex until -ex 'bt 1' -ex 'print total' \
    -ex until -ex 'bt 1' -ex 'print total' -ex continue
assert_frame_after until-loop until 1 sum_loop "$FOR_LINE"
assert_print_after until-loop 'print total' 1 0
assert_command_contains until-loop until 1 '^STEP_LOOP i=0 total=0$'
assert_command_not_contains until-loop until 1 '^STEP_LOOP i=1 '
assert_frame_after until-loop until 2 sum_loop "$LOOP_DONE_LINE"
assert_print_after until-loop 'print total' 2 3
assert_command_contains until-loop until 2 '^STEP_LOOP i=1 total=1$'
assert_command_contains until-loop until 2 '^STEP_LOOP i=2 total=3$'
assert_command_not_contains until-loop until 2 '^STEP_LOOP_DONE '
assert_common_completion until-loop

run_gdb until-same-frame "${COMMON_GDB[@]}" \
    -ex "break $SRC:$CALL_LINE" -ex run \
    -ex "until $SRC:$AFTER_ADD_LINE" -ex 'bt 1' \
    -ex 'print value' -ex 'print local' -ex continue
assert_frame_after until-same-frame until 1 run_case "$AFTER_ADD_LINE"
assert_print_after until-same-frame 'print value' 1 15
assert_print_after until-same-frame 'print local' 1 35
assert_common_completion until-same-frame

run_gdb until-other-frame "${COMMON_GDB[@]}" \
    -ex "break $SRC:$CALL_LINE" -ex run \
    -ex "until $SRC:$ENTER_PRINT_LINE" -ex 'bt 1' -ex continue
assert_frame_after until-other-frame until 1 main "$MAIN_CALL_LINE"
assert_command_contains until-other-frame until 1 '^STEP_ENTER input=10 adjusted=15$'
assert_command_contains until-other-frame until 1 '^STEP_CASE input=10 value=15 local=35 after=36$'
assert_common_completion until-other-frame

run_gdb advance-other-frame "${COMMON_GDB[@]}" \
    -ex "break $SRC:$CALL_LINE" -ex run \
    -ex "advance $SRC:$ENTER_PRINT_LINE" -ex 'bt 2' \
    -ex 'print input' -ex 'print adjusted' -ex continue
assert_frame_after advance-other-frame advance 1 enter_value "$ENTER_PRINT_LINE"
assert_print_after advance-other-frame 'print input' 1 10
assert_print_after advance-other-frame 'print adjusted' 1 15
assert_command_not_contains advance-other-frame advance 1 '^STEP_ENTER '
assert_common_completion advance-other-frame

run_gdb finish-outermost "${COMMON_GDB[@]}" \
    -ex 'break main' -ex run \
    -ex finish -ex 'bt 1' -ex continue
assert_fixed finish-outermost '"finish" not meaningful in the outermost frame.'
assert_frame_after finish-outermost finish 1 main "$MAIN_ENTRY_LINE"
assert_common_completion finish-outermost

printf '\nFAILURE_COUNT=%d\n' "$FAILURES"
if [[ "$FAILURES" -ne 0 ]]; then
    printf 'STEP_BOUNDARY_ASSERTIONS_FAILED failures=%d checks_passed=%d\n' "$FAILURES" "$CHECKS"
    exit 1
fi

date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf 'ALL_STEP_BOUNDARY_ASSERTIONS_PASSED\n'
printf 'SUMMARY scenarios=8 checks=%d step=enter_value:%s next=run_case:%s finish=return15_at:%s until_loop=%s,%s until_same_frame=%s until_other_frame=main:%s advance_other_frame=enter_value:%s negative_finish_outermost=ok failure_count=0\n' \
    "$CHECKS" "$ENTRY_LINE" "$AFTER_CALL_LINE" "$CALL_LINE" \
    "$FOR_LINE" "$LOOP_DONE_LINE" "$AFTER_ADD_LINE" "$MAIN_CALL_LINE" "$ENTER_PRINT_LINE"
