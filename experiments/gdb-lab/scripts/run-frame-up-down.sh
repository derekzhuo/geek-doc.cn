#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/frame-up-down"
SCEN="$CTX/scenarios"
BIN="$CTX/frame_stack"
SRC="src/frame_stack.c"
EXPECTED_CFLAGS="-g -O0 -Wall -Wextra -fno-omit-frame-pointer"
export CC="${CC:-gcc}"

printf '$ bash scripts/run-frame-up-down.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release

rm -rf "$CTX"
mkdir -p "$SCEN"
make frame-up-down-bin CC="$CC" CFLAGS="$EXPECTED_CFLAGS" || exit 1

OBSERVE_LINE=$(grep -n -F 'printf("FRAME_OBSERVE' "$SRC" | head -n 1 | cut -d: -f1)
if [[ -z "$OBSERVE_LINE" ]]; then
    echo "SOURCE_LINE_MISSING observe=$OBSERVE_LINE"
    exit 1
fi
printf 'SOURCE_LINES observe=%s\n' "$OBSERVE_LINE"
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
    local expected_rc="${EXPECTED_GDB_RC:-0}"
    local -a gdb_cmd=(gdb)

    if command -v stdbuf >/dev/null 2>&1; then
        gdb_cmd=(stdbuf -o0 -e0 gdb)
    fi

    printf '\n===== SCENARIO %s =====\n' "$name"
    printf '$ gdb -q -nx -batch %s' "$BIN"
    printf ' %q' "$@"
    printf '\n'
    "${gdb_cmd[@]}" -q -nx -batch "$BIN" "$@" 2>&1 | tee "$out"
    local rc=${PIPESTATUS[0]}
    printf '[gdb_exit=%d]\n' "$rc"
    printf '%s\n' "$rc" > "$SCEN/$name.rc"

    local rc_ok=0
    if [[ "$expected_rc" == "any" ]]; then
        [[ "$rc" -eq 0 || "$rc" -eq 1 ]] && rc_ok=1
    else
        [[ "$rc" -eq "$expected_rc" ]] && rc_ok=1
    fi

    if [[ "$rc_ok" -eq 1 ]]; then
        pass "$name gdb_exit=$rc expected=$expected_rc"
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

assert_absent() {
    local name="$1"
    local pattern="$2"
    if grep -Eq "$pattern" "$SCEN/$name.out"; then
        fail "$name unexpected_regex=$pattern"
    else
        pass "$name absent=$pattern"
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
    local count
    count=$( { grep -Eo "$pattern" "$SCEN/$name.out" || true; } | wc -l | tr -d ' ')
    if [[ "$count" -eq "$expected" ]]; then
        pass "$name count=$expected pattern=$pattern"
    else
        fail "$name count expected=$expected actual=$count pattern=$pattern"
    fi
}

assert_flat_regex() {
    local name="$1"
    local pattern="$2"
    local flat
    flat=$(tr '\n' ' ' < "$SCEN/$name.out")
    if grep -Eq "$pattern" <<<"$flat"; then
        pass "$name sequence=$pattern"
    else
        fail "$name missing_sequence=$pattern"
    fi
}

COMMON=(-ex 'set pagination off' -ex 'set debuginfod enabled off' -ex 'set trace-commands on')
AT_OBSERVE=(-ex "break $SRC:$OBSERVE_LINE" -ex 'run')
FINAL_OK='FRAME_RESULT answer=3600 total=7200'
EXITED_OK='\[Inferior 1 \(process [0-9]+\) exited normally\]'

run_gdb help "${COMMON[@]}" \
    -ex 'help frame apply' \
    -ex 'help frame apply all' \
    -ex 'help frame apply level' \
    -ex 'help frame' \
    -ex 'help up' \
    -ex 'help down'
assert_fixed help 'Usage: frame apply COUNT [OPTION]... COMMAND'
assert_fixed help 'frame apply all -- Apply a command to all frames.'
assert_fixed help 'Usage: frame apply level LEVEL... [OPTION]... COMMAND'
assert_fixed help 'With a negative COUNT argument, applies the command on outermost -COUNT frames.'
assert_fixed help 'frame, f'
assert_contains help 'Select and print stack frame that called this one.'
assert_contains help 'Select and print stack frame called by this one.'

run_gdb selection "${COMMON[@]}" "${AT_OBSERVE[@]}" \
    -ex 'bt' \
    -ex 'frame' \
    -ex 'set $stop_pc = $pc' \
    -ex 'up 1' \
    -ex 'frame' \
    -ex 'print frame_id' \
    -ex 'bt' \
    -ex 'up 1' \
    -ex 'frame' \
    -ex 'print frame_id' \
    -ex 'up' \
    -ex 'printf "AFTER_FAILED_UP selected_frame_id=%d\n", frame_id' \
    -ex 'frame 0' \
    -ex 'up 2' \
    -ex 'down 2' \
    -ex 'printf "AFTER_OFFSET_ROUNDTRIP selected_frame_id=%d\n", frame_id' \
    -ex 'down' \
    -ex 'printf "AFTER_FAILED_DOWN selected_frame_id=%d\n", frame_id' \
    -ex 'frame 99' \
    -ex 'printf "AFTER_BAD_FRAME selected_frame_id=%d\n", frame_id' \
    -ex 'frame level 1' \
    -ex 'printf "AFTER_FRAME_LEVEL selected_frame_id=%d\n", frame_id' \
    -ex 'frame 0' \
    -ex 'printf "PC_ROUNDTRIP_EQUAL=%d\n", $pc == $stop_pc' \
    -ex 'continue'
assert_contains selection '^#0  inner_observe \(frame_id=100, caller_id=200\) at src/frame_stack.c'
assert_contains selection '^#1  0x[0-9a-f]+ in middle_frame \(frame_id=200\) at src/frame_stack.c'
assert_contains selection '^#2  0x[0-9a-f]+ in main \(\) at src/frame_stack.c'
assert_absent selection '^\*[[:space:]]*#[0-9]+'
assert_fixed selection 'Initial frame selected; you cannot go up.'
assert_fixed selection 'AFTER_FAILED_UP selected_frame_id=300'
assert_fixed selection 'Bottom (innermost) frame selected; you cannot go down.'
assert_fixed selection 'AFTER_FAILED_DOWN selected_frame_id=100'
assert_fixed selection 'No frame at level 99.'
assert_fixed selection 'AFTER_BAD_FRAME selected_frame_id=100'
assert_fixed selection 'AFTER_OFFSET_ROUNDTRIP selected_frame_id=100'
assert_fixed selection 'AFTER_FRAME_LEVEL selected_frame_id=200'
assert_fixed selection 'PC_ROUNDTRIP_EQUAL=1'
assert_fixed selection "$FINAL_OK"
assert_contains selection "$EXITED_OK"

EXPECTED_GDB_RC=any run_gdb oversized-counts "${COMMON[@]}" "${AT_OBSERVE[@]}" \
    -ex 'up 9' \
    -ex 'printf "AFTER_UP_9 selected_frame_id=%d\n", frame_id' \
    -ex 'down 9' \
    -ex 'printf "AFTER_DOWN_9 selected_frame_id=%d\n", frame_id' \
    -ex 'continue'
assert_fixed oversized-counts 'AFTER_UP_9 selected_frame_id=300'
assert_fixed oversized-counts 'AFTER_DOWN_9 selected_frame_id=100'
assert_fixed oversized-counts "$FINAL_OK"

run_gdb apply-all "${COMMON[@]}" "${AT_OBSERVE[@]}" \
    -ex 'frame 1' \
    -ex 'frame apply all p frame_id' \
    -ex 'printf "SELECTED_AFTER_ALL=%d\n", frame_id' \
    -ex 'continue'
assert_flat_regex apply-all '#0  inner_observe.*\$[0-9]+ = 100.*#1  0x.*\$[0-9]+ = 200.*#2  0x.*\$[0-9]+ = 300'
assert_fixed apply-all 'SELECTED_AFTER_ALL=200'
assert_fixed apply-all "$FINAL_OK"

run_gdb apply-level-order "${COMMON[@]}" "${AT_OBSERVE[@]}" \
    -ex 'frame apply level 2 0 p frame_id' \
    -ex 'continue'
assert_flat_regex apply-level-order '#2  0x.*\$[0-9]+ = 300.*#0  inner_observe.*\$[0-9]+ = 100'
assert_count apply-level-order '^#1[[:space:]]' 0
assert_fixed apply-level-order "$FINAL_OK"

run_gdb apply-count "${COMMON[@]}" "${AT_OBSERVE[@]}" \
    -ex 'frame apply 2 p frame_id' \
    -ex 'continue'
assert_flat_regex apply-count '#0  inner_observe.*\$[0-9]+ = 100.*#1  0x.*\$[0-9]+ = 200'
assert_count apply-count '^#2[[:space:]]' 0
assert_fixed apply-count "$FINAL_OK"

run_gdb apply-quiet "${COMMON[@]}" "${AT_OBSERVE[@]}" \
    -ex 'frame apply all -q p frame_id' \
    -ex 'continue'
assert_count apply-quiet '^\$[0-9]+ = 100$' 1
assert_count apply-quiet '^\$[0-9]+ = 200$' 1
assert_count apply-quiet '^\$[0-9]+ = 300$' 1
assert_count apply-quiet '^#[0-9]+[[:space:]]' 0
assert_fixed apply-quiet "$FINAL_OK"

EXPECTED_GDB_RC=any run_gdb apply-error-default "${COMMON[@]}" "${AT_OBSERVE[@]}" \
    -ex 'frame apply level 2 1 0 p caller_id' \
    -ex 'printf "AFTER_DEFAULT_ERROR selected_frame_id=%d\n", frame_id'
assert_count apply-error-default '^No symbol "caller_id" in current context\.$' 1
assert_count apply-error-default '^#2[[:space:]]' 1
assert_count apply-error-default '^#1[[:space:]]' 0
assert_count apply-error-default '^#0[[:space:]]' 0
assert_fixed apply-error-default 'AFTER_DEFAULT_ERROR selected_frame_id=100'

EXPECTED_GDB_RC=any run_gdb apply-error-continue "${COMMON[@]}" "${AT_OBSERVE[@]}" \
    -ex 'frame apply level 2 1 0 -c p caller_id' \
    -ex 'printf "AFTER_CONTINUE_ERROR selected_frame_id=%d\n", frame_id'
assert_count apply-error-continue '^No symbol "caller_id" in current context\.$' 2
assert_count apply-error-continue '^#2[[:space:]]' 1
assert_count apply-error-continue '^#1[[:space:]]' 1
assert_count apply-error-continue '^#0[[:space:]]' 1
assert_count apply-error-continue '^\$[0-9]+ = 200$' 1
assert_fixed apply-error-continue 'AFTER_CONTINUE_ERROR selected_frame_id=100'

EXPECTED_GDB_RC=any run_gdb apply-error-silent "${COMMON[@]}" "${AT_OBSERVE[@]}" \
    -ex 'frame apply level 2 1 0 -s p caller_id' \
    -ex 'printf "AFTER_SILENT_ERROR selected_frame_id=%d\n", frame_id'
assert_count apply-error-silent '^No symbol "caller_id" in current context\.$' 0
assert_count apply-error-silent '^#2[[:space:]]' 0
assert_count apply-error-silent '^#1[[:space:]]' 0
assert_count apply-error-silent '^#0[[:space:]]' 1
assert_count apply-error-silent '^\$[0-9]+ = 200$' 1
assert_fixed apply-error-silent 'AFTER_SILENT_ERROR selected_frame_id=100'

EXPECTED_GDB_RC=any run_gdb apply-bad-level "${COMMON[@]}" "${AT_OBSERVE[@]}" \
    -ex 'frame apply level 99 p frame_id' \
    -ex 'printf "AFTER_BAD_APPLY_LEVEL selected_frame_id=%d\n", frame_id'
assert_absent apply-bad-level 'No frame at level 99\.'
assert_count apply-bad-level '^#[0-9]+[[:space:]]' 0
assert_fixed apply-bad-level 'AFTER_BAD_APPLY_LEVEL selected_frame_id=100'

run_gdb thread-apply-compare "${COMMON[@]}" "${AT_OBSERVE[@]}" \
    -ex 'frame 1' \
    -ex 'thread apply all p frame_id' \
    -ex 'continue'
assert_contains thread-apply-compare '^Thread 1 \('
assert_count thread-apply-compare '^\$[0-9]+ = 100$' 1
assert_count thread-apply-compare '^\$[0-9]+ = 200$' 0
assert_count thread-apply-compare '^\$[0-9]+ = 300$' 0
assert_fixed thread-apply-compare "$FINAL_OK"

printf '\n===== FINAL SUMMARY =====\n'
if [[ "$FAILURES" -ne 0 ]]; then
    printf 'FRAME_UP_DOWN_FAILED failures=%d checks=%d\n' "$FAILURES" "$CHECKS"
    exit 1
fi
date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf 'ALL_FRAME_UP_DOWN_ASSERTIONS_PASSED\n'
printf 'FAILURE_COUNT=0 CHECK_COUNT=%d\n' "$CHECKS"
printf 'SUMMARY frame_selection no_argument_frame up_down_offsets boundary_errors_preserve_selection pc_roundtrip frame_apply_all_level_count_quiet error_abort_continue_silent thread_apply_scope final_resume\n'
