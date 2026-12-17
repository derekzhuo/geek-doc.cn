#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/print-formats"
SCEN="$CTX/scenarios"
BIN="$CTX/print_formats"
SRC="src/print_formats.c"
EXPECTED_CFLAGS="-g -O0 -Wall -Wextra -fno-omit-frame-pointer"
export CC="${CC:-gcc}"

printf '$ bash scripts/run-print-formats.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release

rm -rf "$CTX"
mkdir -p "$SCEN"
make print-formats-bin CC="$CC" CFLAGS="$EXPECTED_CFLAGS" || exit 1

RESULT_LINE=$(grep -n -F 'printf("FORMAT_RESULT' "$SRC" | head -n 1 | cut -d: -f1)
if [[ -z "$RESULT_LINE" ]]; then
    echo "SOURCE_LINE_MISSING FORMAT_RESULT"
    exit 1
fi
printf 'SOURCE_LINES format_result=%s\n' "$RESULT_LINE"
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
    local text="$4"
    local output
    output=$(command_output "$name" "$command" "$occurrence")
    if grep -Fq -- "$text" <<<"$output"; then
        fail "$name command=$command occurrence=$occurrence unexpected=$text output=$output"
    else
        pass "$name command=$command occurrence=$occurrence absent=$text"
    fi
}

assert_value() {
    local name="$1"
    local command="$2"
    local occurrence="$3"
    local expected="$4"
    local output value
    output=$(command_output "$name" "$command" "$occurrence")
    value=$(awk '/^\$[0-9]+ = / { print; exit }' <<<"$output")
    if grep -Eq "^\\\$[0-9]+ = ${expected}$" <<<"$value"; then
        pass "$name command=$command occurrence=$occurrence value=$expected"
    else
        fail "$name command=$command occurrence=$occurrence expected=$expected actual=$value output=$output"
    fi
}

assert_final_and_exit() {
    local name="$1"
    assert_fixed "$name" 'FORMAT_RESULT number=42 negative=-1 word=0x3f800001 pi=3.1415926535897931 letter=65 text=GDB pointed=42'
    assert_count "$name" '^FORMAT_RESULT ' 1
    assert_contains "$name" '\[Inferior 1 \(process [0-9]+\) exited normally\]'
}

COMMON=(-ex 'set pagination off' -ex 'set debuginfod enabled off' -ex 'set trace-commands on')
BP_RESULT="break $SRC:$RESULT_LINE"
START=(-ex "$BP_RESULT" -ex 'run')

run_gdb help "${COMMON[@]}" -ex 'help print' -ex 'help x'
assert_fixed help 'Usage: print [[OPTION]... --] [/FMT] [EXP]'
assert_fixed help 'EXP may be preceded with /FMT, where FMT is a format letter'
assert_fixed help 'but no count or size letter (see "x" command).'
assert_fixed help 't(binary), f(float), a(address), i(instruction), c(char), s(string)'
assert_fixed help 'z(hex, zero padded on the left)'

run_gdb radix "${COMMON[@]}" "${START[@]}" \
    -ex 'print number' \
    -ex 'print/x number' \
    -ex 'print/d number' \
    -ex 'print/d negative' \
    -ex 'print/u negative' \
    -ex 'print/x negative' \
    -ex 'print/o negative' \
    -ex 'print/t number' \
    -ex 'print/t negative' \
    -ex 'print/z number' \
    -ex 'print number' \
    -ex 'continue'
assert_command_contains radix run 1 'Breakpoint 1, main \(\) at src/print_formats.c:15'
assert_value radix 'print number' 1 '42'
assert_value radix 'print/x number' 1 '0x2a'
assert_value radix 'print/d number' 1 '42'
assert_value radix 'print/d negative' 1 '-1'
assert_value radix 'print/u negative' 1 '4294967295'
assert_value radix 'print/x negative' 1 '0xffffffff'
assert_value radix 'print/o negative' 1 '037777777777'
assert_value radix 'print/t number' 1 '101010'
assert_value radix 'print/t negative' 1 '11111111111111111111111111111111'
assert_value radix 'print/z number' 1 '0x0000002a'
assert_value radix 'print number' 2 '42'
assert_final_and_exit radix

run_gdb float-bits "${COMMON[@]}" "${START[@]}" \
    -ex 'ptype word' \
    -ex 'print sizeof(word)' \
    -ex 'print sizeof(pi)' \
    -ex 'print/f word' \
    -ex 'print (float) word' \
    -ex 'print/x pi' \
    -ex 'print/t pi' \
    -ex 'print/d pi' \
    -ex 'print (int) pi' \
    -ex 'print word' \
    -ex 'continue'
assert_command_contains float-bits 'ptype word' 1 'type = unsigned int'
assert_value float-bits 'print sizeof(word)' 1 '4'
assert_value float-bits 'print sizeof(pi)' 1 '8'
assert_value float-bits 'print/f word' 1 '1\.00000012'
assert_value float-bits 'print (float) word' 1 '1\.06535322e\+09'
assert_value float-bits 'print/x pi' 1 '0x400921fb54442d18'
assert_value float-bits 'print/t pi' 1 '100000000001001001000011111101101010100010001000010110100011000'
assert_value float-bits 'print/d pi' 1 '4614256656552045848'
assert_value float-bits 'print (int) pi' 1 '3'
assert_value float-bits 'print word' 1 '1065353217'
assert_final_and_exit float-bits

run_gdb char-pointer "${COMMON[@]}" "${START[@]}" \
    -ex 'print/c letter' \
    -ex 'print/d letter' \
    -ex 'print/x letter' \
    -ex 'print/c number' \
    -ex 'print text' \
    -ex 'print/s text' \
    -ex 'print/x text' \
    -ex 'print/c text' \
    -ex 'print pointer' \
    -ex 'print/x pointer' \
    -ex 'print/d pointer' \
    -ex 'print/x *pointer' \
    -ex 'print/s number' \
    -ex 'print/s *text' \
    -ex 'print/s (char *) number' \
    -ex 'continue'
assert_value char-pointer 'print/c letter' 1 "65 'A'"
assert_value char-pointer 'print/d letter' 1 '65'
assert_value char-pointer 'print/x letter' 1 '0x41'
assert_value char-pointer 'print/c number' 1 "42 '\\*'"
assert_command_contains char-pointer 'print text' 1 '^\$[0-9]+ = 0x[0-9a-f]+ "GDB"$'
assert_command_contains char-pointer 'print/s text' 1 '^\$[0-9]+ = 0x[0-9a-f]+ "GDB"$'
assert_value char-pointer 'print/x text' 1 '0x[0-9a-f]+'
assert_command_not_contains char-pointer 'print/c text' 1 "71 'G'"
assert_value char-pointer 'print/c text' 1 "[0-9]+ '.*'"
assert_command_contains char-pointer 'print pointer' 1 '^\$[0-9]+ = \(int \*\) 0x[0-9a-f]+$'
assert_value char-pointer 'print/x pointer' 1 '0x[0-9a-f]+'
assert_value char-pointer 'print/d pointer' 1 '[0-9]+'
assert_value char-pointer 'print/x *pointer' 1 '0x2a'
assert_value char-pointer 'print/s number' 1 '42'
assert_value char-pointer 'print/s *text' 1 "71 'G'"
assert_command_contains char-pointer 'print/s (char *) number' 1 '<error: Cannot access memory at address 0x2a>'
assert_final_and_exit char-pointer

run_gdb invalid-formats "${COMMON[@]}" "${START[@]}" \
    -ex 'print/q number' \
    -ex 'print/4x number' \
    -ex 'print/xw number' \
    -ex 'print/i number' \
    -ex 'print/x number' \
    -ex 'print/1x number' \
    -ex 'print number' \
    -ex 'continue'
assert_command_contains invalid-formats 'print/q number' 1 'Undefined output format "q"\.'
assert_command_contains invalid-formats 'print/4x number' 1 'Item count other than 1 is meaningless in "print" command\.'
assert_command_contains invalid-formats 'print/xw number' 1 'Size letters are meaningless in "print" command\.'
assert_command_contains invalid-formats 'print/i number' 1 'Format letter "i" is meaningless in "print" command\.'
assert_value invalid-formats 'print/x number' 1 '0x2a'
assert_value invalid-formats 'print/1x number' 1 '0x2a'
assert_value invalid-formats 'print number' 1 '42'
assert_final_and_exit invalid-formats

run_gdb value-history "${COMMON[@]}" "${START[@]}" \
    -ex 'print/x number' \
    -ex 'print number' \
    -ex 'print/d $1' \
    -ex 'print/x $2' \
    -ex 'continue'
assert_command_contains value-history 'print/x number' 1 '^\$1 = 0x2a$'
assert_command_contains value-history 'print number' 1 '^\$2 = 42$'
assert_command_contains value-history 'print/d $1' 1 '^\$3 = 42$'
assert_command_contains value-history 'print/x $2' 1 '^\$4 = 0x2a$'
assert_final_and_exit value-history

printf '\n===== FINAL SUMMARY =====\n'
if [[ "$FAILURES" -ne 0 ]]; then
    printf 'PRINT_FORMATS_FAILED failures=%d checks=%d\n' "$FAILURES" "$CHECKS"
    exit 1
fi
date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf 'ALL_PRINT_FORMAT_ASSERTIONS_PASSED\n'
printf 'FAILURE_COUNT=0 CHECK_COUNT=%d\n' "$CHECKS"
printf 'SUMMARY number42_hex2a signed_minus1_u4294967295 octal037777777777 binary42_101010 word_float_raw1.00000012 numeric_cast1.06535322e09 pi_hex400921fb54442d18 char_A65 pointer_address_separate_from_pointee invalid_q_count4_size_w_i rejected history_reused program_values_unchanged\n'
