#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/display-printf"
SCEN="$CTX/scenarios"
BIN="$CTX/display_printf"
SRC="src/display_printf.c"
EXPECTED_CFLAGS="-g -O0 -Wall -Wextra -fno-omit-frame-pointer"
export CC="${CC:-gcc}"

printf '$ bash scripts/run-display-printf.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release

rm -rf "$CTX"
mkdir -p "$SCEN"
make display-printf-bin CC="$CC" CFLAGS="$EXPECTED_CFLAGS" || exit 1

LOOP_LINE=$(grep -n -F 'printf("LOOP counter' "$SRC" | head -n 1 | cut -d: -f1)
AFTER_LOOP_LINE=$(grep -n -F '(void)record(counter);' "$SRC" | head -n 1 | cut -d: -f1)
RESULT_LINE=$(grep -n -F 'printf("DISPLAY_RESULT' "$SRC" | head -n 1 | cut -d: -f1)
if [[ -z "$LOOP_LINE" || -z "$AFTER_LOOP_LINE" || -z "$RESULT_LINE" ]]; then
    echo "SOURCE_LINE_MISSING loop=$LOOP_LINE after_loop=$AFTER_LOOP_LINE result=$RESULT_LINE"
    exit 1
fi
printf 'SOURCE_LINES loop=%s after_loop=%s result=%s\n' \
    "$LOOP_LINE" "$AFTER_LOOP_LINE" "$RESULT_LINE"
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
    local expected_rc="$2"
    shift 2
    local out="$SCEN/$name.out"

    printf '\n===== SCENARIO %s =====\n' "$name"
    printf '$ gdb -q -nx -batch %q' "$BIN"
    printf ' %q' "$@"
    printf '\n'
    gdb -q -nx -batch "$BIN" "$@" 2>&1 | tee "$out"
    local rc=${PIPESTATUS[0]}
    printf '[gdb_exit=%d]\n' "$rc"
    printf '%s\n' "$rc" > "$SCEN/$name.rc"
    if [[ "$expected_rc" == "any" ]]; then
        pass "$name gdb_exit recorded=$rc"
    elif [[ "$rc" -eq "$expected_rc" ]]; then
        pass "$name gdb_exit=$rc"
    else
        fail "$name gdb_exit expected=$expected_rc actual=$rc"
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

command_flat() {
    local name="$1"
    local command="$2"
    local occurrence="$3"
    command_output "$name" "$command" "$occurrence" | tr '\n' ' '
}

assert_cmd_regex() {
    local name="$1"
    local command="$2"
    local occurrence="$3"
    local pattern="$4"
    local output
    output=$(command_flat "$name" "$command" "$occurrence")
    if grep -Eq "$pattern" <<<"$output"; then
        pass "$name command=$command occurrence=$occurrence contains=$pattern"
    else
        fail "$name command=$command occurrence=$occurrence missing=$pattern output=$output"
    fi
}

assert_cmd_absent() {
    local name="$1"
    local command="$2"
    local occurrence="$3"
    local pattern="$4"
    local output
    output=$(command_flat "$name" "$command" "$occurrence")
    if grep -Eq "$pattern" <<<"$output"; then
        fail "$name command=$command occurrence=$occurrence unexpectedly_matches=$pattern output=$output"
    else
        pass "$name command=$command occurrence=$occurrence absent=$pattern"
    fi
}

assert_cmd_empty() {
    local name="$1"
    local command="$2"
    local occurrence="$3"
    local output
    output=$(command_output "$name" "$command" "$occurrence")
    if [[ -z "$output" ]]; then
        pass "$name command=$command occurrence=$occurrence has_no_output"
    else
        fail "$name command=$command occurrence=$occurrence unexpected_output=$output"
    fi
}

assert_fixed_count() {
    local name="$1"
    local text="$2"
    local expected="$3"
    local actual
    actual=$(grep -Fc -- "$text" "$SCEN/$name.out")
    if [[ "$actual" -eq "$expected" ]]; then
        pass "$name count=$expected text=$text"
    else
        fail "$name count expected=$expected actual=$actual text=$text"
    fi
}

COMMON=(
    -ex 'set pagination off'
    -ex 'set debuginfod enabled off'
    -ex 'set trace-commands on'
)

run_gdb help 0 "${COMMON[@]}" \
    -ex 'help display' \
    -ex 'help undisplay' \
    -ex 'help disable display' \
    -ex 'help enable display' \
    -ex 'help printf'
assert_fixed help 'Print value of expression EXP each time the program stops.'
assert_fixed help 'Usage: display[/FMT] EXP'
assert_fixed help 'With no argument, display all currently requested auto-display expressions.'
assert_fixed help 'Usage: undisplay [NUM]...'
assert_fixed help 'No argument means cancel all automatic-display expressions.'
assert_fixed help '"delete display" has the same effect as this command.'
assert_fixed help 'Usage: disable display [NUM]...'
assert_fixed help 'No argument means disable all automatic-display expressions.'
assert_fixed help 'Usage: enable display [NUM]...'
assert_fixed help 'Formatted printing, like the C "printf" function.'

run_gdb basic 0 "${COMMON[@]}" \
    -ex "break $SRC:$LOOP_LINE" \
    -ex run \
    -ex 'display counter' \
    -ex 'display/x total' \
    -ex 'display counter + iteration' \
    -ex 'info display' \
    -ex 'print counter' \
    -ex 'printf "MANUAL counter=%d total=%d\n", counter, total' \
    -ex 'printf "HISTORY first=%d\n", $1' \
    -ex continue \
    -ex continue \
    -ex continue
assert_cmd_empty basic 'display counter' 1
assert_cmd_empty basic 'display/x total' 1
assert_cmd_regex basic 'info display' 1 '1: +y +counter'
assert_cmd_regex basic 'info display' 1 '2: +y +/x total'
assert_cmd_regex basic 'info display' 1 '3: +y +counter \+ iteration'
assert_fixed basic '$1 = 1'
assert_fixed basic 'MANUAL counter=1 total=2'
assert_fixed basic 'HISTORY first=1'
assert_cmd_regex basic 'continue' 1 '1: counter = 2'
assert_cmd_regex basic 'continue' 1 '2: /x total = 0x6'
assert_cmd_regex basic 'continue' 1 '3: counter \+ iteration = 22'
assert_cmd_regex basic 'continue' 2 '1: counter = 3'
assert_cmd_regex basic 'continue' 2 '2: /x total = 0xc'
assert_cmd_regex basic 'continue' 2 '3: counter \+ iteration = 33'
assert_fixed basic 'DISPLAY_RESULT counter=4 total=21 name=display-lab ratio=1.50'
assert_contains basic 'Inferior 1 .* exited normally'
assert_fixed_count basic '1: counter = ' 2

run_gdb manage 0 "${COMMON[@]}" \
    -ex "break $SRC:$LOOP_LINE" \
    -ex "break $SRC:$AFTER_LOOP_LINE" \
    -ex run \
    -ex 'display counter' \
    -ex 'display total' \
    -ex continue \
    -ex 'disable display 1' \
    -ex 'info display' \
    -ex continue \
    -ex 'enable display 1' \
    -ex 'info display' \
    -ex continue \
    -ex 'undisplay 2' \
    -ex 'info display' \
    -ex 'delete display 1' \
    -ex 'info display' \
    -ex continue
assert_cmd_regex manage 'info display' 1 '1: +n +counter'
assert_cmd_regex manage 'info display' 1 '2: +y +total'
assert_cmd_regex manage 'continue' 2 '2: total = 12'
assert_cmd_absent manage 'continue' 2 '1: counter = 3'
assert_cmd_regex manage 'info display' 2 '1: +y +counter'
assert_cmd_regex manage 'info display' 2 '2: +y +total'
assert_cmd_regex manage 'continue' 3 '1: counter = 4'
assert_cmd_regex manage 'continue' 3 '2: total = 12'
assert_cmd_regex manage 'info display' 3 '1: +y +counter'
assert_cmd_absent manage 'info display' 3 '2: +[yn] +total'
assert_cmd_regex manage 'info display' 4 'There are no auto-display expressions now.'
assert_fixed manage 'There are no auto-display expressions now.'
assert_fixed manage 'DISPLAY_RESULT counter=4 total=21 name=display-lab ratio=1.50'

run_gdb scope 0 "${COMMON[@]}" \
    -ex "break $SRC:$LOOP_LINE" \
    -ex run \
    -ex 'display iteration' \
    -ex 'break accumulate' \
    -ex 'disable 1' \
    -ex continue \
    -ex 'info display' \
    -ex up \
    -ex 'info display' \
    -ex 'frame 0' \
    -ex finish \
    -ex 'printf "CALLER counter=%d iteration=%d\n", counter, iteration'
assert_cmd_regex scope 'continue' 1 'Breakpoint 2, accumulate'
assert_cmd_absent scope 'continue' 1 '1: iteration = '
assert_cmd_regex scope 'info display' 1 '1: +y +iteration \(cannot be evaluated in the current context\)'
assert_cmd_regex scope 'up' 1 '#1 .* in main .*src/display_printf.c:31'
assert_cmd_regex scope 'info display' 2 '1: +y +iteration'
assert_cmd_absent scope 'info display' 2 'cannot be evaluated'
assert_cmd_regex scope 'finish' 1 '1: iteration = 20'
assert_fixed scope 'CALLER counter=2 iteration=20'

run_gdb printf 0 "${COMMON[@]}" \
    -ex "break $SRC:$LOOP_LINE" \
    -ex run \
    -ex 'print counter' \
    -ex 'printf "FMT counter=%02d total=%d hex=%#x name=%s ratio=%.2f pct=%% char=%c\n", counter, total, counter, name, ratio, 65' \
    -ex 'printf "HISTORY again=%d\n", $1' \
    -ex 'set trace-commands off' \
    -ex 'printf "NO_NEWLINE"' \
    -ex 'printf "|NEXT\n"' \
    -ex 'set trace-commands on' \
    -ex 'info display' \
    -ex 'printf "BADQ %q\n", counter' \
    -ex 'printf "RECOVER_AFTER_Q %d\n", counter' \
    -ex 'printf "MISSING %d\n"' \
    -ex 'printf "RECOVER_AFTER_MISSING %d\n", total' \
    -ex continue \
    -ex continue \
    -ex continue
assert_fixed printf '$1 = 1'
assert_fixed printf 'FMT counter=01 total=2 hex=0x1 name=display-lab ratio=1.50 pct=% char=A'
assert_fixed printf 'HISTORY again=1'
assert_fixed printf 'NO_NEWLINE|NEXT'
assert_fixed printf 'There are no auto-display expressions now.'
assert_fixed printf "Unrecognized format specifier 'q' in printf"
assert_fixed printf 'RECOVER_AFTER_Q 1'
assert_fixed printf 'Wrong number of arguments for specified format-string'
assert_fixed printf 'RECOVER_AFTER_MISSING 2'
assert_fixed printf 'DISPLAY_RESULT counter=4 total=21 name=display-lab ratio=1.50'

run_gdb errors 0 "${COMMON[@]}" \
    -ex 'display counter' \
    -ex "break $SRC:$LOOP_LINE" \
    -ex run \
    -ex 'info display' \
    -ex 'display absent_xyz' \
    -ex 'display counter' \
    -ex 'info display' \
    -ex 'undisplay 99' \
    -ex 'undisplay 1' \
    -ex 'info display' \
    -ex continue \
    -ex continue \
    -ex continue
assert_fixed errors 'No symbol "counter" in current context.'
assert_fixed errors 'There are no auto-display expressions now.'
assert_fixed errors 'No symbol "absent_xyz" in current context.'
assert_cmd_regex errors 'info display' 2 '1: +y +counter'
assert_contains errors 'No display number 99'
assert_fixed errors 'There are no auto-display expressions now.'
assert_fixed errors 'DISPLAY_RESULT counter=4 total=21 name=display-lab ratio=1.50'

printf '\n===== SUMMARY =====\n'
printf 'CHECKS=%d FAILURES=%d\n' "$CHECKS" "$FAILURES"
if [[ "$FAILURES" -ne 0 ]]; then
    echo 'ALL_DISPLAY_PRINTF_ASSERTIONS_FAILED'
    exit 1
fi
echo 'ALL_DISPLAY_PRINTF_ASSERTIONS_PASSED'
exit 0
