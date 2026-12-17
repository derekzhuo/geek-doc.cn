#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/continue-ignore"
SCEN="$CTX/scenarios"
BIN="$CTX/continue_ignore"
SRC="src/continue_ignore.c"
EXPECTED_CFLAGS="-g -O0 -Wall -Wextra -fno-omit-frame-pointer"
export CC="${CC:-gcc}"

printf '$ bash scripts/run-continue-ignore.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release

rm -rf "$CTX"
mkdir -p "$SCEN"
rm -f "$BIN"
make continue-ignore-bin CFLAGS="$EXPECTED_CFLAGS" || exit 1

EVENT_LINE=$(grep -n -F 'printf("HIT_EVENT' "$SRC" | head -n 1 | cut -d: -f1)
OTHER_LINE=$(grep -n -F 'printf("HIT_OTHER' "$SRC" | head -n 1 | cut -d: -f1)
DONE_LINE=$(grep -n -F 'printf("IGNORE_DONE' "$SRC" | head -n 1 | cut -d: -f1)
if [[ -z "$EVENT_LINE" || -z "$OTHER_LINE" || -z "$DONE_LINE" ]]; then
    echo "SOURCE_LINE_MISSING event=$EVENT_LINE other=$OTHER_LINE done=$DONE_LINE"
    exit 1
fi
printf 'SOURCE_LINES event=%s other=%s done=%s loop=17\n' \
    "$EVENT_LINE" "$OTHER_LINE" "$DONE_LINE"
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

assert_print_i() {
    local name="$1"
    local occurrence="$2"
    local expected="$3"
    local output value
    output=$(command_output "$name" 'print i' "$occurrence")
    value=$(awk '/^\$[0-9]+ = / { print; exit }' <<<"$output")
    if grep -Eq "^\\\$[0-9]+ = ${expected}$" <<<"$value"; then
        pass "$name print_i occurrence=$occurrence value=$expected"
    else
        fail "$name print_i occurrence=$occurrence expected=$expected actual=$value output=$output"
    fi
}

assert_info_hit() {
    local name="$1"
    local occurrence="$2"
    local expected="$3"
    local output
    output=$(command_output "$name" 'info breakpoints' "$occurrence")
    if grep -Eq "breakpoint already hit ${expected} time" <<<"$output"; then
        pass "$name info occurrence=$occurrence hit=$expected"
    else
        fail "$name info occurrence=$occurrence expected_hit=$expected output=$output"
    fi
}

assert_info_ignore() {
    local name="$1"
    local occurrence="$2"
    local expected="$3"
    local output
    output=$(command_output "$name" 'info breakpoints' "$occurrence")
    if grep -Fq "ignore next $expected hits" <<<"$output"; then
        pass "$name info occurrence=$occurrence ignore=$expected"
    else
        fail "$name info occurrence=$occurrence expected_ignore=$expected output=$output"
    fi
}

assert_info_no_ignore() {
    local name="$1"
    local occurrence="$2"
    local output
    output=$(command_output "$name" 'info breakpoints' "$occurrence")
    if grep -Fq 'ignore next' <<<"$output"; then
        fail "$name info occurrence=$occurrence unexpected_ignore output=$output"
    else
        pass "$name info occurrence=$occurrence no_pending_ignore"
    fi
}

assert_all_events_and_exit() {
    local name="$1"
    assert_count "$name" '^HIT_EVENT i=[0-7] value=[0-9]+$' 8
    assert_count "$name" '^HIT_OTHER i=[0-7]$' 8
    assert_fixed "$name" 'IGNORE_DONE count=8 total=280'
    assert_contains "$name" '\[Inferior 1 \(process [0-9]+\) exited normally\]'
}

COMMON=(-ex 'set pagination off' -ex 'set debuginfod enabled off' -ex 'set trace-commands on')
BP_EVENT="break $SRC:$EVENT_LINE"
BP_OTHER="break $SRC:$OTHER_LINE"

run_gdb help "${COMMON[@]}" -ex 'help ignore' -ex 'help continue'
assert_fixed help 'Set ignore-count of breakpoint number N to COUNT.'
assert_fixed help 'Usage is `ignore N COUNT'
assert_fixed help 'which means to set the ignore count of that breakpoint to N - 1'

run_gdb pre-run-ignore "${COMMON[@]}" \
    -ex "$BP_EVENT" -ex 'ignore 1 3' -ex 'info breakpoints' \
    -ex 'run' -ex 'print i' -ex 'info breakpoints' -ex 'kill'
assert_info_ignore pre-run-ignore 1 3
assert_command_contains pre-run-ignore run 1 'Breakpoint 1, process_item \(i=3\)'
assert_print_i pre-run-ignore 1 3
assert_info_hit pre-run-ignore 2 4
assert_info_no_ignore pre-run-ignore 2
assert_count pre-run-ignore '^HIT_EVENT i=[0-2] value=[0-9]+$' 3

run_gdb current-ignore "${COMMON[@]}" \
    -ex "$BP_EVENT" -ex 'run' \
    -ex 'ignore 1 3' -ex 'info breakpoints' \
    -ex 'continue' -ex 'print i' -ex 'info breakpoints' \
    -ex 'ignore 1 2' -ex 'continue' -ex 'print i' -ex 'info breakpoints' \
    -ex 'disable 1' -ex 'continue' -ex 'info breakpoints'
assert_info_ignore current-ignore 1 3
assert_print_i current-ignore 1 4
assert_info_hit current-ignore 2 5
assert_info_no_ignore current-ignore 2
assert_print_i current-ignore 2 7
assert_info_hit current-ignore 3 8
assert_info_no_ignore current-ignore 3
assert_command_contains current-ignore info 4 '1[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+n'
assert_all_events_and_exit current-ignore

run_gdb clear-zero "${COMMON[@]}" \
    -ex "$BP_EVENT" -ex 'run' \
    -ex 'ignore 1 4' -ex 'info breakpoints' \
    -ex 'ignore 1 0' -ex 'info breakpoints' \
    -ex 'continue' -ex 'print i' \
    -ex 'disable 1' -ex 'continue'
assert_info_ignore clear-zero 1 4
assert_info_no_ignore clear-zero 2
assert_print_i clear-zero 1 1
assert_all_events_and_exit clear-zero

run_gdb large-ignore "${COMMON[@]}" \
    -ex "$BP_EVENT" -ex 'ignore 1 20' -ex 'run' -ex 'info breakpoints'
assert_command_contains large-ignore run 1 'IGNORE_DONE count=8 total=280'
assert_command_contains large-ignore run 1 'exited normally'
assert_count large-ignore '^Breakpoint 1, process_item' 0
assert_info_hit large-ignore 1 8
assert_info_ignore large-ignore 1 12
assert_all_events_and_exit large-ignore

run_gdb continue-n "${COMMON[@]}" \
    -ex "$BP_EVENT" -ex 'run' \
    -ex 'continue 3' -ex 'print i' -ex 'info breakpoints' \
    -ex 'continue 1' -ex 'print i' \
    -ex 'disable 1' -ex 'continue'
assert_print_i continue-n 1 3
assert_info_hit continue-n 1 4
assert_info_no_ignore continue-n 1
assert_print_i continue-n 2 4
assert_all_events_and_exit continue-n

run_gdb continue-overwrites "${COMMON[@]}" \
    -ex "$BP_EVENT" -ex 'run' \
    -ex 'ignore 1 5' -ex 'info breakpoints' \
    -ex 'continue 2' -ex 'print i' -ex 'info breakpoints' -ex 'kill'
assert_info_ignore continue-overwrites 1 5
assert_print_i continue-overwrites 1 2
assert_info_hit continue-overwrites 2 3
assert_info_no_ignore continue-overwrites 2

run_gdb non-bp-continue "${COMMON[@]}" \
    -ex "$BP_EVENT" -ex 'run' -ex 'next' \
    -ex 'continue 3' -ex 'print i' -ex 'info breakpoints' -ex 'kill'
assert_contains non-bp-continue '^8[[:space:]]+printf\("HIT_OTHER'
assert_print_i non-bp-continue 1 1
assert_info_hit non-bp-continue 1 2

run_gdb other-breakpoint "${COMMON[@]}" \
    -ex "$BP_EVENT" -ex "$BP_OTHER" -ex 'run' \
    -ex 'continue 3' -ex 'print i' -ex 'info breakpoints' -ex 'kill'
assert_command_contains other-breakpoint continue 1 'Breakpoint 2, process_item \(i=0\)'
assert_print_i other-breakpoint 1 0
assert_info_ignore other-breakpoint 1 2

run_gdb temporary-breakpoint "${COMMON[@]}" \
    -ex "tbreak $SRC:$EVENT_LINE" -ex 'run' \
    -ex 'info breakpoints' -ex 'continue'
assert_command_contains temporary-breakpoint run 1 'Temporary breakpoint 1, process_item \(i=0\)'
assert_command_contains temporary-breakpoint info 1 'No breakpoints, watchpoints, tracepoints, or catchpoints.'
assert_all_events_and_exit temporary-breakpoint

run_gdb invalid-number "${COMMON[@]}" \
    -ex "$BP_EVENT" -ex 'ignore 9 3' -ex 'run' -ex 'print i' -ex 'kill'
assert_command_contains invalid-number ignore 1 'No breakpoint number 9\.'
assert_print_i invalid-number 1 0

printf '\n===== FINAL SUMMARY =====\n'
if [[ "$FAILURES" -ne 0 ]]; then
    printf 'CONTINUE_IGNORE_FAILED failures=%d checks=%d\n' "$FAILURES" "$CHECKS"
    exit 1
fi
date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf 'ALL_CONTINUE_IGNORE_ASSERTIONS_PASSED\n'
printf 'FAILURE_COUNT=0 CHECK_COUNT=%d\n' "$CHECKS"
printf 'SUMMARY before_run_ignore3=stop_i3 current_i0_ignore3=stop_i4 current_i4_ignore2=stop_i7 continue3_from_i0=stop_i3 continue2_after_ignore5=stop_i2 clear0_next=stop_i1 large20_hits8_remaining12 other_bp2_stops_i0 tbreak_deleted_after_i0 invalid_bp9_rejected all_8_events_executed\n'
