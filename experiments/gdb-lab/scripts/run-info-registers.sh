#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/info-registers"
SCEN="$CTX/scenarios"
BIN="$CTX/registers_frame"
O2_BIN="$CTX/registers_frame_O2"
SRC="src/registers_frame.c"
EXPECTED_CFLAGS="-g -O0 -Wall -Wextra -fno-omit-frame-pointer"
O2_CFLAGS="-g -O2 -Wall -Wextra -fomit-frame-pointer"
export CC="${CC:-gcc}"

printf '$ bash scripts/run-info-registers.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release

rm -rf "$CTX"
mkdir -p "$SCEN"
make info-registers-bin CC="$CC" CFLAGS="$EXPECTED_CFLAGS" || exit 1
"$CC" $O2_CFLAGS -o "$O2_BIN" "$SRC" || exit 1
printf 'O2_COMPILE %s %s\n' "$CC" "$O2_CFLAGS"

OBSERVE_LINE=$(grep -n -F 'volatile int observed = local + saved;' "$SRC" | head -n 1 | cut -d: -f1)
RESULT_LINE=$(grep -n -F 'printf("REGISTERS_RESULT' "$SRC" | head -n 1 | cut -d: -f1)
if [[ -z "$OBSERVE_LINE" || -z "$RESULT_LINE" ]]; then
    echo "SOURCE_LINE_MISSING observe=$OBSERVE_LINE result=$RESULT_LINE"
    exit 1
fi
printf 'SOURCE_LINES observe=%s result=%s\n' "$OBSERVE_LINE" "$RESULT_LINE"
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
ENTRY=(-ex 'break *leaf_probe' -ex 'run')
BODY=(-ex "break $SRC:$OBSERVE_LINE" -ex 'run')

run_gdb help "${COMMON[@]}" -ex 'help info registers' -ex 'help info all-registers'
assert_fixed help 'List of integer registers and their contents, for selected stack frame.'
assert_fixed help 'One or more register names as argument means describe the given registers.'
assert_fixed help 'List of all registers and their contents, for selected stack frame.'

EXPECTED_GDB_RC=1 run_gdb no-process "${COMMON[@]}" -ex 'info registers rip' -ex 'p/x $pc'
assert_contains no-process 'The program has no registers now.'
assert_contains no-process 'No registers.'

run_gdb entry-formats "${COMMON[@]}" "${ENTRY[@]}" \
    -ex 'info registers' \
    -ex 'info registers rip rdi rsp rbp' \
    -ex 'p/x $rdi' \
    -ex 'p/d $rdi' \
    -ex 'p/t $rdi' \
    -ex 'set $entry_fp = $rbp' \
    -ex 'set $entry_return = *(unsigned long *)$rsp' \
    -ex 'p/x $entry_fp' \
    -ex 'p/x $entry_return' \
    -ex 'x/1gx $rsp' \
    -ex 'x/i $rip' \
    -ex 'info all-registers xmm0' \
    -ex 'continue'
assert_cmd_regex entry-formats 'info registers rip rdi rsp rbp' 'rip[[:space:]]+0x[0-9a-f]+.*rdi[[:space:]]+0x2a.*rsp[[:space:]]+0x[0-9a-f]+.*rbp[[:space:]]+0x[0-9a-f]+'
assert_cmd_regex entry-formats 'info registers' 'rax[[:space:]]+0x[0-9a-f]+.*rip[[:space:]]+0x[0-9a-f]+.*eflags[[:space:]]+0x[0-9a-f]+'
assert_cmd_fixed entry-formats 'p/x $rdi' '= 0x2a'
assert_cmd_fixed entry-formats 'p/d $rdi' '= 42'
assert_cmd_fixed entry-formats 'p/t $rdi' '= 101010'
assert_cmd_regex entry-formats 'x/1gx $rsp' '0x7f[f0-9a-f]+:.*0x[0-9a-f]+'
assert_cmd_regex entry-formats 'x/i $rip' '=> 0x[0-9a-f]+ <leaf_probe>:.*(endbr64|push)'
assert_cmd_fixed entry-formats 'info all-registers xmm0' 'uint128 ='
assert_fixed entry-formats 'LEAF token=42 local=49 saved=126 observed=175'
assert_fixed entry-formats 'REGISTERS_RESULT answer=222'
assert_contains entry-formats '\[Inferior 1 \(process [0-9]+\) exited normally\]'

run_gdb frame "${COMMON[@]}" "${ENTRY[@]}" \
    -ex 'set $entry_fp = $rbp' \
    -ex 'set $entry_return = *(unsigned long *)$rsp' \
    -ex "break $SRC:$OBSERVE_LINE" \
    -ex 'continue' \
    -ex 'info registers rip rsp rbp' \
    -ex 'print $pc == $rip' \
    -ex 'print $sp == $rsp' \
    -ex 'print $fp == $rbp' \
    -ex 'x/i $pc' \
    -ex 'x/4bx $pc' \
    -ex 'x/gx $rbp' \
    -ex 'x/gx $rbp+8' \
    -ex 'set $saved_fp = *(unsigned long *)$rbp' \
    -ex 'set $return_pc = *(unsigned long *)($rbp + 8)' \
    -ex 'print $saved_fp == $entry_fp' \
    -ex 'print $return_pc == $entry_return' \
    -ex 'info symbol $return_pc' \
    -ex 'info frame' \
    -ex 'bt 2' \
    -ex 'continue'
assert_cmd_regex frame 'info registers rip rsp rbp' 'rip[[:space:]]+0x[0-9a-f]+.*rsp[[:space:]]+0x[0-9a-f]+.*rbp[[:space:]]+0x[0-9a-f]+'
assert_cmd_fixed frame 'print $pc == $rip' '= 1'
assert_cmd_fixed frame 'print $sp == $rsp' '= 1'
assert_cmd_fixed frame 'print $fp == $rbp' '= 1'
assert_cmd_regex frame 'x/i $pc' '=> 0x[0-9a-f]+ <leaf_probe\+[0-9]+>:.*mov'
assert_cmd_regex frame 'x/gx $rbp' '0x7f[f0-9a-f]+:.*0x0*7f[f0-9a-f]+'
assert_cmd_regex frame 'x/gx $rbp+8' '0x7f[f0-9a-f]+:.*0x[0-9a-f]+'
assert_cmd_fixed frame 'print $saved_fp == $entry_fp' '= 1'
assert_cmd_fixed frame 'print $return_pc == $entry_return' '= 1'
assert_cmd_regex frame 'info symbol $return_pc' 'caller_probe \+ [0-9]+ in section \.text'
assert_contains frame 'Stack level 0, frame at 0x7f[f0-9a-f]+:'
assert_contains frame 'rip = 0x[0-9a-f]+ in leaf_probe'
assert_contains frame 'Saved registers:'
assert_contains frame 'leaf_probe .* at src/registers_frame.c'
assert_contains frame 'caller_probe .* at src/registers_frame.c'
assert_fixed frame 'REGISTERS_RESULT answer=222'

run_gdb errors "${COMMON[@]}" "${BODY[@]}" \
    -ex 'info registers no_such_reg' \
    -ex 'info registers /x' \
    -ex 'info registers rip' \
    -ex 'p/x $pc' \
    -ex 'continue'
assert_cmd_fixed errors 'info registers no_such_reg' "Invalid register \`no_such_reg'"
assert_cmd_fixed errors 'info registers /x' "Invalid register \`/x'"
assert_cmd_regex errors 'info registers rip' 'rip[[:space:]]+0x[0-9a-f]+'
assert_cmd_regex errors 'p/x $pc' '= 0x[0-9a-f]+'
assert_fixed errors 'REGISTERS_RESULT answer=222'
assert_contains errors '\[Inferior 1 \(process [0-9]+\) exited normally\]'

run_gdb_on optimized "$O2_BIN" "${COMMON[@]}" \
    -ex 'disassemble leaf_probe' \
    -ex "break $SRC:$OBSERVE_LINE" \
    -ex 'run' \
    -ex 'info registers rip rsp rbp' \
    -ex 'x/i $pc' \
    -ex 'continue'
assert_contains optimized 'Dump of assembler code for function leaf_probe:'
assert_absent optimized 'push[[:space:]]+%rbp'
assert_absent optimized 'mov[[:space:]]+%rsp,%rbp'
assert_cmd_regex optimized 'info registers rip rsp rbp' 'rip[[:space:]]+0x[0-9a-f]+.*rsp[[:space:]]+0x7f[f0-9a-f]+.*rbp[[:space:]]+0x[0-9a-f]+'
assert_fixed optimized 'REGISTERS_RESULT answer=222'

printf '\n===== FINAL SUMMARY =====\n'
if [[ "$FAILURES" -ne 0 ]]; then
    printf 'INFO_REGISTERS_FAILED failures=%d checks=%d\n' "$FAILURES" "$CHECKS"
    exit 1
fi
date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf 'ALL_INFO_REGISTERS_ASSERTIONS_PASSED\n'
printf 'FAILURE_COUNT=0 CHECK_COUNT=%d\n' "$CHECKS"
printf 'SUMMARY entry_rdi42_formats_hex_dec_binary pc_sp_fp_aliases x86_64_rbp_chain saved_fp_and_return_pc_match_entry invalid_register_and_info_slash_x_rejected no_process_diagnostic O2_omits_rbp_prologue\n'
