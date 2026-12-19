#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/info-locals-args"
SCEN="$CTX/scenarios"
BIN="$CTX/locals_args"
O2_BIN="$CTX/locals_args_O2"
SRC="src/locals_args.c"
EXPECTED_CFLAGS="-g -O0 -Wall -Wextra -fno-omit-frame-pointer"
O2_CFLAGS="-g -O2 -Wall -Wextra -fomit-frame-pointer"
export CC="${CC:-gcc}"

printf '$ bash scripts/run-info-locals-args.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release

rm -rf "$CTX"
mkdir -p "$SCEN"
make info-locals-args-bin CC="$CC" CFLAGS="$EXPECTED_CFLAGS" || exit 1
"$CC" $O2_CFLAGS -o "$O2_BIN" "$SRC" || exit 1
printf 'O2_COMPILE %s %s\n' "$CC" "$O2_CFLAGS"

BLOCK_LINE=$(grep -n -F 'printf("BLOCK_ARGS' "$SRC" | head -n 1 | cut -d: -f1)
OBSERVE_LINE=$(grep -n -F 'printf("LOCALS_OBSERVE' "$SRC" | head -n 1 | cut -d: -f1)
RESULT_LINE=$(grep -n -F 'printf("LOCALS_RESULT' "$SRC" | head -n 1 | cut -d: -f1)
if [[ -z "$BLOCK_LINE" || -z "$OBSERVE_LINE" || -z "$RESULT_LINE" ]]; then
    echo "SOURCE_LINE_MISSING block=$BLOCK_LINE observe=$OBSERVE_LINE result=$RESULT_LINE"
    exit 1
fi
printf 'SOURCE_LINES block=%s observe=%s result=%s\n' "$BLOCK_LINE" "$OBSERVE_LINE" "$RESULT_LINE"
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

run_gdb_on() {
    local name="$1"
    local binary="$2"
    shift 2
    local out="$SCEN/$name.out"
    local expected_rc="${EXPECTED_GDB_RC:-0}"

    printf '\n===== SCENARIO %s =====\n' "$name"
    printf '$ gdb -q -nx -batch %q' "$binary"
    printf ' %q' "$@"
    printf '\n'
    gdb -q -nx -batch "$binary" "$@" 2>&1 | tee "$out"
    local rc=${PIPESTATUS[0]}
    printf '[gdb_exit=%d]\n' "$rc"
    printf '%s\n' "$rc" > "$SCEN/$name.rc"
    if [[ "$rc" -eq "$expected_rc" ]]; then
        pass "$name gdb_exit=$rc"
    else
        fail "$name gdb_exit expected=$expected_rc actual=$rc"
    fi
}

run_gdb() {
    local name="$1"
    shift
    run_gdb_on "$name" "$BIN" "$@"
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

command_output() {
    local name="$1"
    local command="$2"
    awk -v cmd="+$command" '
        $0 == cmd || index($0, cmd " ") == 1 { active = 1; next }
        active && /^\+/ { exit }
        active { print }
    ' "$SCEN/$name.out"
}

command_flat() {
    local name="$1"
    local command="$2"
    command_output "$name" "$command" | tr '\n' ' '
}

assert_cmd_regex() {
    local name="$1"
    local command="$2"
    local pattern="$3"
    local output
    output=$(command_flat "$name" "$command")
    if grep -Eq "$pattern" <<<"$output"; then
        pass "$name command=$command contains=$pattern"
    else
        fail "$name command=$command missing=$pattern output=$output"
    fi
}

assert_cmd_absent() {
    local name="$1"
    local command="$2"
    local pattern="$3"
    local output
    output=$(command_flat "$name" "$command")
    if grep -Eq "$pattern" <<<"$output"; then
        fail "$name command=$command unexpected=$pattern output=$output"
    else
        pass "$name command=$command absent=$pattern"
    fi
}

assert_cmd_fixed() {
    local name="$1"
    local command="$2"
    local text="$3"
    local output
    output=$(command_output "$name" "$command")
    if grep -Fq -- "$text" <<<"$output"; then
        pass "$name command=$command fixed=$text"
    else
        fail "$name command=$command missing_text=$text output=$output"
    fi
}

COMMON=(-ex 'set pagination off' -ex 'set debuginfod enabled off' -ex 'set trace-commands on')
AT_BLOCK=(-ex "break $SRC:$BLOCK_LINE" -ex 'run')
FINAL_OK='LOCALS_RESULT answer=1360 total=1367 module_total=1313'

run_gdb help "${COMMON[@]}" -ex 'help info locals' -ex 'help info args'
assert_fixed help 'Usage: info locals [-q] [-t TYPEREGEXP] [NAMEREGEXP]'
assert_fixed help 'Usage: info args [-q] [-t TYPEREGEXP] [NAMEREGEXP]'

EXPECTED_GDB_RC=1 run_gdb no-process "${COMMON[@]}" -ex 'info args' -ex 'info locals'
assert_cmd_fixed no-process 'info args' 'No frame selected.'
assert_cmd_fixed no-process 'info locals' 'No frame selected.'

run_gdb current-frame "${COMMON[@]}" "${AT_BLOCK[@]}" \
    -ex 'info args' \
    -ex 'info locals' \
    -ex 'info args b' \
    -ex 'info locals local_' \
    -ex 'print module_total' \
    -ex 'continue'
assert_cmd_regex current-frame 'info args' 'token = 73.*bias = 47|bias = 47.*token = 73'
assert_cmd_regex current-frame 'info locals' 'block_value = 1073.*local_sum = 120.*observed = 240.*result ='
assert_cmd_fixed current-frame 'info args b' 'bias = 47'
assert_cmd_absent current-frame 'info args b' 'token = 73'
assert_cmd_fixed current-frame 'info locals local_' 'local_sum = 120'
assert_cmd_absent current-frame 'info locals local_' 'observed = 240'
assert_cmd_fixed current-frame 'print module_total' '$1 = 0'
assert_fixed current-frame 'BLOCK_ARGS token=73 bias=47 local_sum=120 observed=240 block=1073'
assert_fixed current-frame "$FINAL_OK"
assert_contains current-frame '\[Inferior 1 \(process [0-9]+\) exited normally\]'

run_gdb caller-frame "${COMMON[@]}" "${AT_BLOCK[@]}" \
    -ex 'bt 3' \
    -ex 'up' \
    -ex 'info args' \
    -ex 'info locals' \
    -ex 'print token' \
    -ex 'print middle_local' \
    -ex 'frame 0' \
    -ex 'printf "INNER_FRAME token=%d bias=%d\n", token, bias' \
    -ex 'continue'
assert_contains caller-frame '#0  inspect_frame .* at src/locals_args.c'
assert_contains caller-frame '#1  .*middle_frame .* at src/locals_args.c'
assert_cmd_fixed caller-frame 'info args' 'token = 42'
assert_cmd_fixed caller-frame 'info locals' 'middle_local = 47'
assert_cmd_fixed caller-frame 'print token' '$1 = 42'
assert_cmd_fixed caller-frame 'print middle_local' '$2 = 47'
assert_fixed caller-frame 'INNER_FRAME token=73 bias=47'
assert_fixed caller-frame "$FINAL_OK"

run_gdb scope "${COMMON[@]}" \
    -ex "break $SRC:$BLOCK_LINE" \
    -ex "break $SRC:$OBSERVE_LINE" \
    -ex 'run' \
    -ex 'print block_value' \
    -ex 'continue' \
    -ex 'info args' \
    -ex 'info locals' \
    -ex 'print block_value' \
    -ex 'info locals block' \
    -ex 'print result' \
    -ex 'continue'
assert_cmd_fixed scope 'print block_value' '$1 = 1073'
assert_contains scope 'No symbol "block_value" in current context\.'
assert_cmd_regex scope 'info args' 'token = 73.*bias = 47|bias = 47.*token = 73'
assert_cmd_fixed scope 'info locals' 'result = 1313'
assert_cmd_absent scope 'info locals' 'block_value ='
assert_cmd_absent scope 'info locals block' 'block_value ='
assert_contains scope 'No matching locals\.'
assert_contains scope '\$2 = 1313'
assert_fixed scope "$FINAL_OK"
assert_contains scope '\[Inferior 1 \(process [0-9]+\) exited normally\]'

run_gdb_on optimized "$O2_BIN" "${COMMON[@]}" \
    -ex "break $SRC:$BLOCK_LINE" \
    -ex "break $SRC:$OBSERVE_LINE" \
    -ex 'run' \
    -ex 'info args' \
    -ex 'info locals' \
    -ex 'print result' \
    -ex 'continue' \
    -ex 'info locals result' \
    -ex 'printf "O2_AFTER result=%d\n", result' \
    -ex 'continue'
assert_cmd_regex optimized 'info args' 'token = 73.*bias = 47|bias = 47.*token = 73'
assert_cmd_fixed optimized 'info locals' 'result = <optimized out>'
assert_cmd_fixed optimized 'print result' '$1 = <optimized out>'
assert_cmd_fixed optimized 'info locals result' 'result = 1313'
assert_fixed optimized 'O2_AFTER result=1313'
assert_fixed optimized "$FINAL_OK"
assert_contains optimized '\[Inferior 1 \(process [0-9]+\) exited normally\]'

printf '\n===== FINAL SUMMARY =====\n'
if [[ "$FAILURES" -ne 0 ]]; then
    printf 'INFO_LOCALS_ARGS_FAILED failures=%d checks=%d\n' "$FAILURES" "$CHECKS"
    exit 1
fi
date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf 'ALL_INFO_LOCALS_ARGS_ASSERTIONS_PASSED\n'
printf 'FAILURE_COUNT=0 CHECK_COUNT=%d\n' "$CHECKS"
printf 'SUMMARY current_frame_args_locals regex_filters caller_frame_token42 inner_frame_token73 lexical_block_visibility uninitialized_and_optimized_out_result after_assignment_result1313 no_stack_diagnostic\n'
