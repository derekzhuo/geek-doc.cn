#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/examine-memory"
SCEN="$CTX/scenarios"
BIN="$CTX/examine_memory"
SRC="src/examine_memory.c"
EXPECTED_CFLAGS="-g -O0 -Wall -Wextra -fno-omit-frame-pointer"
export CC="${CC:-gcc}"

printf '$ bash scripts/run-examine-memory.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release

rm -rf "$CTX"
mkdir -p "$SCEN"
make examine-memory-bin CC="$CC" CFLAGS="$EXPECTED_CFLAGS" || exit 1

RESULT_LINE=$(grep -n -F 'printf("EXAMINE_RESULT' "$SRC" | head -n 1 | cut -d: -f1)
if [[ -z "$RESULT_LINE" ]]; then
    echo "SOURCE_LINE_MISSING EXAMINE_RESULT"
    exit 1
fi
printf 'SOURCE_LINES examine_result=%s\n' "$RESULT_LINE"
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

assert_cmd_fixed() {
    local name="$1"
    local command="$2"
    local occurrence="$3"
    local text="$4"
    local output
    output=$(command_output "$name" "$command" "$occurrence")
    if grep -Fq -- "$text" <<<"$output"; then
        pass "$name command=$command occurrence=$occurrence fixed=$text"
    else
        fail "$name command=$command occurrence=$occurrence missing_text=$text output=$output"
    fi
}

assert_cmd_not_fixed() {
    local name="$1"
    local command="$2"
    local occurrence="$3"
    local text="$4"
    local output
    output=$(command_output "$name" "$command" "$occurrence")
    if grep -Fq -- "$text" <<<"$output"; then
        fail "$name command=$command occurrence=$occurrence unexpected=$text output=$output"
    else
        pass "$name command=$command occurrence=$occurrence absent=$text"
    fi
}

assert_cmd_empty() {
    local name="$1"
    local command="$2"
    local occurrence="$3"
    local output
    output=$(command_output "$name" "$command" "$occurrence")
    if [[ -z "$(tr -d '[:space:]' <<<"$output")" ]]; then
        pass "$name command=$command occurrence=$occurrence produced_no_value"
    else
        fail "$name command=$command occurrence=$occurrence expected_empty output=$output"
    fi
}

assert_final_and_exit() {
    local name="$1"
    assert_fixed "$name" 'EXAMINE_RESULT number=42 pointed=42 result=0x00002a24 text=GDB second=A'
    assert_contains "$name" '\[Inferior 1 \(process [0-9]+\) exited normally\]'
}

COMMON=(-ex 'set pagination off' -ex 'set debuginfod enabled off' -ex 'set trace-commands on')
BP_RESULT="break $SRC:$RESULT_LINE"
START=(-ex "$BP_RESULT" -ex 'run')

run_gdb help "${COMMON[@]}" -ex 'help x'
assert_fixed help 'Examine memory: x/FMT ADDRESS.'
assert_fixed help 'Format letters are o(octal), x(hex), d(decimal), u(unsigned decimal),'
assert_fixed help 't(binary), f(float), a(address), i(instruction), c(char), s(string)'
assert_fixed help 'Size letters are b(byte), h(halfword), w(word), g(giant, 8 bytes).'
assert_fixed help 'The specified number of objects of the specified size are printed'
assert_fixed help 'Defaults for format and size letters are those previously used.'
assert_fixed help 'Default count is 1.'
assert_fixed help 'Default address is following last thing printed'

run_gdb units "${COMMON[@]}" "${START[@]}" \
    -ex 'x/8bx packet' \
    -ex 'x/4hx packet' \
    -ex 'x/2wx packet' \
    -ex 'x/1gx packet' \
    -ex 'x/4bx packet+4' \
    -ex 'x/1wx words+1' \
    -ex 'continue'
assert_cmd_regex units 'x/8bx packet' 1 '0x78.*0x56.*0x34.*0x12.*0xef.*0xbe.*0xad.*0xde'
assert_cmd_regex units 'x/4hx packet' 1 '0x5678.*0x1234.*0xbeef.*0xdead'
assert_cmd_regex units 'x/2wx packet' 1 '0x12345678.*0xdeadbeef'
assert_cmd_regex units 'x/1gx packet' 1 '0xdeadbeef12345678'
assert_cmd_regex units 'x/4bx packet+4' 1 'packet\+4.*0xef.*0xbe.*0xad.*0xde'
assert_cmd_regex units 'x/1wx words+1' 1 'words\+4.*0xdeadbeef'
assert_final_and_exit units

run_gdb formats "${COMMON[@]}" "${START[@]}" \
    -ex 'x/1ow packet' \
    -ex 'x/1dw packet+4' \
    -ex 'x/1uw packet+4' \
    -ex 'x/1tw packet' \
    -ex 'x/4cb packet' \
    -ex 'x/1fw &one' \
    -ex 'x/1fg &pi' \
    -ex 'x/1gx &pi' \
    -ex 'x/1xb packet+11' \
    -ex 'x/1zb packet+11' \
    -ex 'continue'
assert_cmd_fixed formats 'x/1ow packet' 1 '02215053170'
assert_cmd_fixed formats 'x/1dw packet+4' 1 '-559038737'
assert_cmd_fixed formats 'x/1uw packet+4' 1 '3735928559'
assert_cmd_fixed formats 'x/1tw packet' 1 '00010010001101000101011001111000'
assert_cmd_fixed formats 'x/4cb packet' 1 "120 'x'"
assert_cmd_fixed formats 'x/4cb packet' 1 "18 '\\022'"
assert_cmd_fixed formats 'x/1fw &one' 1 '1'
assert_cmd_fixed formats 'x/1fg &pi' 1 '3.1415926535897931'
assert_cmd_fixed formats 'x/1gx &pi' 1 '0x400921fb54442d18'
assert_cmd_fixed formats 'x/1xb packet+11' 1 '0x00'
assert_cmd_fixed formats 'x/1zb packet+11' 1 '0x00'
assert_final_and_exit formats

run_gdb strings-instructions "${COMMON[@]}" "${START[@]}" \
    -ex 'x/s text_pool' \
    -ex 'x/3s text_pool' \
    -ex 'x/4i checksum' \
    -ex 'continue'
assert_cmd_regex strings-instructions 'x/s text_pool' 1 'text_pool>.*"GDB"'
assert_cmd_regex strings-instructions 'x/3s text_pool' 1 '"GDB".*text_pool\+4>.*"A".*text_pool\+6>.*"mem"'
assert_cmd_regex strings-instructions 'x/4i checksum' 1 'checksum>.*endbr64.*checksum\+4>.*push.*%rbp.*checksum\+5>.*mov.*%rsp,%rbp.*checksum\+8>.*mov.*%rdi,-0x18\(%rbp\)'
assert_final_and_exit strings-instructions

run_gdb addresses-print "${COMMON[@]}" "${START[@]}" \
    -ex 'print/x packet' \
    -ex 'print/x words' \
    -ex 'print/x &number' \
    -ex 'x/1wx &number' \
    -ex 'print/x number' \
    -ex 'x/1wx pointer' \
    -ex 'print/x *pointer' \
    -ex 'x/1wx (char *) words + 1' \
    -ex 'x/-2wx packet+8' \
    -ex 'continue'
assert_cmd_regex addresses-print 'print/x packet' 1 '\$[0-9]+ = \{0x78, 0x56.*0x47, 0x44'
assert_cmd_regex addresses-print 'print/x words' 1 '\$[0-9]+ = \{0x12345678, 0xdeadbeef\}'
assert_cmd_fixed addresses-print 'x/1wx &number' 1 '0x0000002a'
assert_cmd_regex addresses-print 'print/x number' 1 '\$[0-9]+ = 0x2a'
assert_cmd_fixed addresses-print 'x/1wx pointer' 1 '0x0000002a'
assert_cmd_regex addresses-print 'print/x *pointer' 1 '\$[0-9]+ = 0x2a'
assert_cmd_fixed addresses-print 'x/1wx (char *) words + 1' 1 '0xef123456'
assert_cmd_regex addresses-print 'x/-2wx packet+8' 1 'packet>.*0x12345678.*0xdeadbeef'
assert_final_and_exit addresses-print

run_gdb repetition "${COMMON[@]}" "${START[@]}" \
    -ex 'x/4bx packet' \
    -ex 'x' \
    -ex 'x' \
    -ex 'x/bx packet' \
    -ex 'x/2hx packet' \
    -ex 'x/hx packet+4' \
    -ex 'x/4bx packet' \
    -ex 'x/x' \
    -ex 'x/1wx packet' \
    -ex 'print/x &number' \
    -ex 'x/1wx' \
    -ex 'continue'
assert_cmd_regex repetition x 1 'packet\+4.*0xef.*0xbe.*0xad.*0xde'
assert_cmd_regex repetition x 2 'packet\+8.*0x47.*0x44.*0x42.*0x00'
assert_cmd_fixed repetition 'x/bx packet' 1 '0x78'
assert_cmd_not_fixed repetition 'x/bx packet' 1 '0x56'
assert_cmd_fixed repetition 'x/hx packet+4' 1 '0xbeef'
assert_cmd_fixed repetition 'x/x' 1 '0xef'
assert_cmd_not_fixed repetition 'x/x' 1 '0xbe'
assert_cmd_regex repetition 'x/1wx' 2 'packet\+4.*0xdeadbeef'
assert_final_and_exit repetition

run_gdb errors "${COMMON[@]}" "${START[@]}" \
    -ex 'x' \
    -ex 'x/1wx number' \
    -ex 'x/1xl packet' \
    -ex 'x/1xq packet' \
    -ex 'x/0bx packet' \
    -ex 'x/1wx &number' \
    -ex 'print number' \
    -ex 'continue'
assert_contains errors 'Argument required \(starting display address\)\.'
assert_contains errors 'Cannot access memory at address 0x2a'
assert_contains errors 'Undefined output format "l"\.'
assert_contains errors 'Undefined output format "q"\.'
assert_cmd_empty errors 'x/0bx packet' 1
assert_cmd_fixed errors 'x/1wx &number' 1 '0x0000002a'
assert_cmd_regex errors 'print number' 1 '\$[0-9]+ = 42'
assert_final_and_exit errors

printf '\n===== FINAL SUMMARY =====\n'
if [[ "$FAILURES" -ne 0 ]]; then
    printf 'EXAMINE_MEMORY_FAILED failures=%d checks=%d\n' "$FAILURES" "$CHECKS"
    exit 1
fi
date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf 'ALL_EXAMINE_MEMORY_ASSERTIONS_PASSED\n'
printf 'FAILURE_COUNT=0 CHECK_COUNT=%d\n' "$CHECKS"
printf 'SUMMARY bytes78_56_34_12 halfwords5678_1234 word12345678 giantdeadbeef12345678 strings_GDB_A_mem three_instructions_four count_bare_x_repeats4 omitted_count1 negative2wx_backward zero_count_no_output invalid_address_0x2a rejected session_recovers program_values_unchanged\n'
