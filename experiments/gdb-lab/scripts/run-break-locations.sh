#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/break-locations"
SCEN="$CTX/scenarios"
C_BIN="$CTX/break_locations_c"
CPP_BIN="$CTX/break_locations_cpp"
C_SRC="src/break_locations_c.c"
CPP_SRC="src/break_locations_cpp.cpp"
CFLAGS=(-g -O0 -Wall -Wextra -fno-omit-frame-pointer -no-pie)
CXXFLAGS=("${CFLAGS[@]}" -std=c++17)
export CC="${CC:-gcc}"
export CXX="${CXX:-g++}"
export DEBUGINFOD_URLS=

printf '$ bash scripts/run-break-locations.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
"$CXX" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release
printf 'CFLAGS=%s\n' "${CFLAGS[*]}"
printf 'CXXFLAGS=%s\n' "${CXXFLAGS[*]}"

rm -rf "$CTX"
mkdir -p "$SCEN"
"$CC" "${CFLAGS[@]}" -o "$C_BIN" "$C_SRC" || exit 1
"$CXX" "${CXXFLAGS[@]}" -o "$CPP_BIN" "$CPP_SRC" || exit 1
if command -v file >/dev/null 2>&1; then
    file "$C_BIN" "$CPP_BIN"
fi
readelf -h "$C_BIN" | grep -E 'Type:|Machine:'

FAILURES=0
CHECKS=0

fail() {
    local message="$1"
    printf 'ASSERT_FAILED %s\n' "$message"
    FAILURES=$((FAILURES + 1))
}

pass() {
    local message="$1"
    CHECKS=$((CHECKS + 1))
    printf 'ASSERT_OK %s\n' "$message"
}

assert_contains() {
    local name="$1"
    local pattern="$2"
    if grep -Eq -- "$pattern" "$SCEN/$name.out"; then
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

assert_absent() {
    local name="$1"
    local pattern="$2"
    local rc
    grep -Eq -- "$pattern" "$SCEN/$name.out"
    rc=$?
    if [[ $rc -eq 0 ]]; then
        fail "$name unexpected_regex=$pattern"
    elif [[ $rc -eq 1 ]]; then
        pass "$name absent=$pattern"
    else
        fail "$name grep_error rc=$rc pattern=$pattern"
    fi
}

assert_count() {
    local name="$1"
    local pattern="$2"
    local expected="$3"
    local count
    count=$( { grep -Eo -- "$pattern" "$SCEN/$name.out" || true; } | wc -l | tr -d ' ')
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
    if grep -Eq -- "$pattern" <<<"$flat"; then
        pass "$name sequence=$pattern"
    else
        fail "$name missing_sequence=$pattern"
    fi
}

run_gdb() {
    local name="$1"
    local binary="$2"
    shift 2
    local out="$SCEN/$name.out"
    local -a gdb_cmd=(gdb)

    if command -v stdbuf >/dev/null 2>&1; then
        gdb_cmd=(stdbuf -o0 -e0 gdb)
    fi

    printf '\n===== SCENARIO %s =====\n' "$name"
    printf '$ gdb -q -nx -batch %s' "$binary"
    printf ' %q' "$@"
    printf '\n'

    "${gdb_cmd[@]}" -q -nx -batch "$binary" "$@" 2>&1 | tee "$out"
    local rc=${PIPESTATUS[0]}
    printf '[gdb_exit=%d]\n' "$rc"
    printf '%s\n' "$rc" > "$SCEN/$name.rc"

    if [[ "$rc" -eq 0 ]]; then
        pass "$name gdb_exit=0"
    else
        fail "$name gdb_exit expected=0 actual=$rc"
    fi
}

C_FUNC_LINE=$(grep -n -F 'int doubled = value * 2;' "$C_SRC" | head -n 1 | cut -d: -f1)
C_PRINT_LINE=$(grep -n -F 'printf("C_FUNCTION' "$C_SRC" | head -n 1 | cut -d: -f1)
FILE_LINE=$(grep -n -F 'int multiplied = adjusted * 3;' "$C_SRC" | head -n 1 | cut -d: -f1)
LABEL_LINE=$(grep -n -F 'observe_label:' "$C_SRC" | head -n 1 | cut -d: -f1)
LABEL_PRINT_LINE=$(grep -n -F 'printf("LABEL_TARGET' "$C_SRC" | head -n 1 | cut -d: -f1)
CPP_INT_CALL_LINE=$(grep -n -F 'int_result = geo::math::twice(21)' "$CPP_SRC" | head -n 1 | cut -d: -f1)
CPP_TRIPLE_CALL_LINE=$(grep -n -F 'triple_result = geo::math::deep::triple(5)' "$CPP_SRC" | head -n 1 | cut -d: -f1)
ADDR_HEX=$(nm -n "$C_BIN" | awk '$3 == "address_target" { print $1; exit }')
ADDR="0x$ADDR_HEX"
if [[ "$ADDR_HEX" =~ ^[0-9a-f]+$ ]]; then
    ADDR=$(printf '0x%x' "$((16#$ADDR_HEX))")
fi

if [[ "$C_FUNC_LINE" =~ ^[0-9]+$ ]] \
   && [[ "$C_PRINT_LINE" =~ ^[0-9]+$ ]] \
   && [[ "$FILE_LINE" =~ ^[0-9]+$ ]] \
   && [[ "$LABEL_LINE" =~ ^[0-9]+$ ]] \
   && [[ "$LABEL_PRINT_LINE" =~ ^[0-9]+$ ]] \
   && [[ "$CPP_INT_CALL_LINE" =~ ^[0-9]+$ ]] \
   && [[ "$CPP_TRIPLE_CALL_LINE" =~ ^[0-9]+$ ]]; then
    pass 'source marker line extraction'
else
    fail "source marker line extraction func=$C_FUNC_LINE file=$FILE_LINE label=$LABEL_LINE label_print=$LABEL_PRINT_LINE"
fi

if [[ "$ADDR_HEX" =~ ^[0-9a-f]+$ ]]; then
    pass "nm address_target=$ADDR"
else
    fail "nm address_target invalid=$ADDR"
fi

ELF_TYPE=$(readelf -h "$C_BIN" | awk -F: '/Type:/ { gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2 }')
if [[ "$ELF_TYPE" == "EXEC (Executable file)" || "$ELF_TYPE" == "EXEC" ]]; then
    pass "non-PIE ELF type=$ELF_TYPE"
else
    fail "expected non-PIE EXEC, actual=$ELF_TYPE"
fi

printf 'SOURCE_LINES function=%s function_print=%s file_line=%s label=%s label_print=%s cpp_int_call=%s cpp_triple_call=%s\n' \
    "$C_FUNC_LINE" "$C_PRINT_LINE" "$FILE_LINE" "$LABEL_LINE" "$LABEL_PRINT_LINE" \
    "$CPP_INT_CALL_LINE" "$CPP_TRIPLE_CALL_LINE"
printf 'ADDRESS_TARGET_NM=%s\n' "$ADDR"
nm -n "$C_BIN" | grep -E ' (c_function|line_target|address_target|label_target|main)$'
printf '\n--- %s ---\n' "$C_SRC"
nl -ba "$C_SRC"
printf '\n--- %s ---\n' "$CPP_SRC"
nl -ba "$CPP_SRC"

COMMON=(-ex 'set pagination off' -ex 'set debuginfod enabled off' \
        -ex 'set confirm off' -ex 'set breakpoint pending off' \
        -ex 'set trace-commands on')
C_DONE='C_LOCATIONS_DONE total=77'
CPP_DONE='CPP_LOCATIONS_DONE int=42 double=3.00 triple=15'
EXITED_C='\[Inferior 1 \(process [0-9]+\) exited normally\]'
EXITED_CPP='\[Inferior 1 \(process [0-9]+\) exited normally\]'

run_gdb function "$C_BIN" "${COMMON[@]}" \
    -ex 'break c_function' \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'printf "FUNCTION_STOP value=%d pc=%p\n", value, $pc' \
    -ex 'info line *$pc' \
    -ex 'x/3i $pc' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info breakpoints'
assert_contains function "Breakpoint 1 at 0x[0-9a-f]+: file $C_SRC, line $C_FUNC_LINE\\."
assert_contains function "in c_function at $C_SRC:$C_FUNC_LINE"
assert_contains function "Breakpoint 1, c_function \\(value=7\\) at $C_SRC:$C_FUNC_LINE"
assert_fixed function 'FUNCTION_STOP value=7'
assert_contains function "Line $C_FUNC_LINE of \"$C_SRC\" starts at address 0x[0-9a-f]+"
assert_contains function '=> 0x[0-9a-f]+ <c_function\+[0-9]+>:'
assert_count function '^Breakpoint 1, c_function' 1
assert_contains function 'breakpoint already hit 1 time'
assert_fixed function 'C_FUNCTION value=7 doubled=14'
assert_fixed function "$C_DONE"
assert_contains function "$EXITED_C"

run_gdb file_line "$C_BIN" "${COMMON[@]}" \
    -ex "info line $C_SRC:$FILE_LINE" \
    -ex "break $C_SRC:$FILE_LINE" \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'printf "FILE_LINE_STOP value=%d adjusted=%d pc=%p\n", value, adjusted, $pc' \
    -ex 'info line *$pc' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info breakpoints'
assert_contains file_line "Line $FILE_LINE of \"$C_SRC\" starts at address 0x[0-9a-f]+ <line_target\+[0-9]+>"
assert_contains file_line "Breakpoint 1 at 0x[0-9a-f]+: file $C_SRC, line $FILE_LINE\\."
assert_contains file_line "in line_target at $C_SRC:$FILE_LINE"
assert_contains file_line "Breakpoint 1, line_target \\(value=4\\) at $C_SRC:$FILE_LINE"
assert_fixed file_line 'FILE_LINE_STOP value=4 adjusted=14'
assert_contains file_line "Line $FILE_LINE of \"$C_SRC\" starts at address 0x[0-9a-f]+"
assert_count file_line '^Breakpoint 1, line_target' 1
assert_contains file_line 'breakpoint already hit 1 time'
assert_fixed file_line 'LINE_TARGET adjusted=14 multiplied=42'
assert_fixed file_line "$C_DONE"
assert_contains file_line "$EXITED_C"

RELOCATE_LINE=6
if awk -v n="$RELOCATE_LINE" 'NR == n { exit($0 == "" ? 0 : 1) }' "$C_SRC"; then
    pass "relocation request line $RELOCATE_LINE is blank"
else
    fail "relocation request line $RELOCATE_LINE is not blank"
fi

run_gdb line_relocation "$C_BIN" "${COMMON[@]}" \
    -ex "info line $C_SRC:$RELOCATE_LINE" \
    -ex "break $C_SRC:$RELOCATE_LINE" \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'printf "RELOCATED_STOP value=%d doubled=%d pc=%p\n", value, doubled, $pc' \
    -ex 'info line *$pc' \
    -ex 'continue'
assert_contains line_relocation "Line $RELOCATE_LINE of \"$C_SRC\" is at address 0x[0-9a-f]+ <c_function\+[0-9]+> but contains no code\\."
assert_contains line_relocation "Breakpoint 1 at 0x[0-9a-f]+: file $C_SRC, line $C_PRINT_LINE\\."
assert_contains line_relocation "in c_function at $C_SRC:$C_PRINT_LINE"
assert_contains line_relocation "Breakpoint 1, c_function \\(value=7\\) at $C_SRC:$C_PRINT_LINE"
assert_fixed line_relocation 'RELOCATED_STOP value=7 doubled=14'
assert_contains line_relocation "Line $C_PRINT_LINE of \"$C_SRC\" starts at address 0x[0-9a-f]+"
assert_count line_relocation '^Breakpoint 1, c_function' 1
assert_fixed line_relocation "$C_DONE"
assert_contains line_relocation "$EXITED_C"

run_gdb address "$C_BIN" "${COMMON[@]}" \
    -ex 'info line address_target' \
    -ex "break *$ADDR" \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'printf "ADDRESS_STOP pc=%p\n", $pc' \
    -ex 'info symbol $pc' \
    -ex 'info line *$pc' \
    -ex 'x/4i $pc' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info breakpoints'
assert_contains address "Line 21 of \"$C_SRC\" starts at address $ADDR <address_target>"
assert_contains address "Breakpoint 1 at $ADDR: file $C_SRC, line 21\\."
assert_contains address "in address_target at $C_SRC:21"
assert_contains address "Breakpoint 1, address_target .* at $C_SRC:21"
assert_fixed address "ADDRESS_STOP pc=$ADDR"
assert_contains address 'address_target in section \.text of '
assert_contains address "Line 21 of \"$C_SRC\" starts at address $ADDR <address_target>"
assert_contains address 'endbr64'
assert_contains address 'push[[:space:]]+%rbp'
assert_contains address 'breakpoint already hit 1 time'
assert_fixed address 'ADDRESS_TARGET offset=10'
assert_fixed address "$C_DONE"
assert_contains address "$EXITED_C"

run_gdb label "$C_BIN" "${COMMON[@]}" \
    -ex 'break label_target:observe_label' \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'printf "LABEL_STOP pc=%p result=%d\n", $pc, result' \
    -ex 'info line *$pc' \
    -ex 'x/2i $pc' \
    -ex 'continue' \
    -ex 'info breakpoints'
assert_contains label "Breakpoint 1 at 0x[0-9a-f]+: file $C_SRC, line $LABEL_LINE\\."
assert_contains label 'label_target:observe_label'
assert_contains label "Breakpoint 1, label_target \\(value=6\\) at $C_SRC:$LABEL_PRINT_LINE"
assert_fixed label 'LABEL_STOP '
assert_contains label 'LABEL_STOP pc=0x[0-9a-f]+ result=11'
assert_contains label "Line $LABEL_PRINT_LINE of \"$C_SRC\" starts at address 0x[0-9a-f]+ <label_target\+[0-9]+>"
assert_count label '^Breakpoint 1, label_target' 1
assert_contains label 'breakpoint already hit 1 time'
assert_fixed label 'LABEL_TARGET result=11'
assert_fixed label "$C_DONE"
assert_contains label "$EXITED_C"

run_gdb invalid_locations "$C_BIN" "${COMMON[@]}" \
    -ex 'break no_such_location_target' \
    -ex "break $C_SRC:9999" \
    -ex 'break observe_label' \
    -ex 'info breakpoints' \
    -ex 'printf "INVALID_ERRORS_DONE\n"' \
    -ex 'run' \
    -ex 'info breakpoints'
assert_fixed invalid_locations 'Function "no_such_location_target" not defined.'
assert_fixed invalid_locations 'No line 9999 in file "src/break_locations_c.c".'
assert_fixed invalid_locations 'Function "observe_label" not defined.'
assert_count invalid_locations 'No breakpoints, watchpoints, tracepoints, or catchpoints\.' 2
assert_fixed invalid_locations 'INVALID_ERRORS_DONE'
assert_absent invalid_locations '^1[[:space:]]+breakpoint'
assert_absent invalid_locations '^Breakpoint 1, '
assert_fixed invalid_locations "$C_DONE"
assert_contains invalid_locations "$EXITED_C"

run_gdb cpp_int "$CPP_BIN" "${COMMON[@]}" \
    -ex 'break geo::math::twice(int)' \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'printf "CPP_INT_STOP value=%d\n", value' \
    -ex 'bt 2' \
    -ex 'info line *$pc' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info breakpoints'
assert_contains cpp_int "in geo::math::twice\\(int\\) at $CPP_SRC:8"
assert_contains cpp_int "Breakpoint 1, geo::math::twice \\(value=21\\) at $CPP_SRC:8"
assert_fixed cpp_int 'CPP_INT_STOP value=21'
assert_contains cpp_int "#1[[:space:]]+0x[0-9a-f]+ in main \\(\\) at $CPP_SRC:$CPP_INT_CALL_LINE"
assert_absent cpp_int 'Breakpoint [0-9.]+, geo::math::twice \(value=1\.5\)'
assert_contains cpp_int 'breakpoint already hit 1 time'
assert_fixed cpp_int 'CPP_TWICE_INT value=21 result=42'
assert_fixed cpp_int 'CPP_TWICE_DOUBLE value=1.5 result=3.0'
assert_fixed cpp_int "$CPP_DONE"
assert_contains cpp_int "$EXITED_CPP"

run_gdb cpp_double "$CPP_BIN" "${COMMON[@]}" \
    -ex "break 'geo::math::twice(double)'" \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'printf "CPP_DOUBLE_STOP value=%.1f\n", value' \
    -ex 'info line *$pc' \
    -ex 'continue' \
    -ex 'info breakpoints'
assert_contains cpp_double "in geo::math::twice\\(double\\) at $CPP_SRC:16"
assert_contains cpp_double "Breakpoint 1, geo::math::twice \\(value=1\\.5\\) at $CPP_SRC:16"
assert_fixed cpp_double 'CPP_DOUBLE_STOP value=1.5'
assert_absent cpp_double 'Breakpoint [0-9.]+, geo::math::twice \(value=21\)'
assert_contains cpp_double 'breakpoint already hit 1 time'
assert_fixed cpp_double 'CPP_TWICE_DOUBLE value=1.5 result=3.0'
assert_fixed cpp_double "$CPP_DONE"
assert_contains cpp_double "$EXITED_CPP"

run_gdb cpp_deep "$CPP_BIN" "${COMMON[@]}" \
    -ex 'break geo::math::deep::triple(int)' \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'printf "CPP_TRIPLE_STOP value=%d\n", value' \
    -ex 'bt 2' \
    -ex 'continue'
assert_contains cpp_deep "in geo::math::deep::triple\\(int\\) at $CPP_SRC:26"
assert_contains cpp_deep "Breakpoint 1, geo::math::deep::triple \\(value=5\\) at $CPP_SRC:26"
assert_fixed cpp_deep 'CPP_TRIPLE_STOP value=5'
assert_contains cpp_deep "#1[[:space:]]+0x[0-9a-f]+ in main \\(\\) at $CPP_SRC:$CPP_TRIPLE_CALL_LINE"
assert_fixed cpp_deep 'CPP_TRIPLE value=5 result=15'
assert_fixed cpp_deep "$CPP_DONE"
assert_contains cpp_deep "$EXITED_CPP"

run_gdb cpp_ambiguous "$CPP_BIN" "${COMMON[@]}" \
    -ex 'info functions twice' \
    -ex 'break twice' \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'printf "AMBIG_FIRST value=%d\n", value' \
    -ex 'continue' \
    -ex 'printf "AMBIG_SECOND value=%.1f\n", value' \
    -ex 'info breakpoints' \
    -ex 'continue'
assert_contains cpp_ambiguous 'double geo::math::twice\(double\);'
assert_contains cpp_ambiguous 'int geo::math::twice\(int\);'
assert_contains cpp_ambiguous 'Breakpoint 1 at 0x[0-9a-f]+: twice\. \(2 locations\)'
assert_contains cpp_ambiguous "1\\.1[[:space:]]+y[[:space:]]+0x[0-9a-f]+ in geo::math::twice\\(int\\) at $CPP_SRC:8"
assert_contains cpp_ambiguous "1\\.2[[:space:]]+y[[:space:]]+0x[0-9a-f]+ in geo::math::twice\\(double\\) at $CPP_SRC:16"
assert_contains cpp_ambiguous 'Breakpoint 1\.1, geo::math::twice \(value=21\)'
assert_fixed cpp_ambiguous 'AMBIG_FIRST value=21'
assert_contains cpp_ambiguous 'Breakpoint 1\.2, geo::math::twice \(value=1\.5\)'
assert_fixed cpp_ambiguous 'AMBIG_SECOND value=1.5'
assert_fixed cpp_ambiguous "$CPP_DONE"
assert_contains cpp_ambiguous "$EXITED_CPP"

printf '\nALL_BREAK_LOCATIONS_ASSERTIONS checks=%d failures=%d\n' "$CHECKS" "$FAILURES"
if [[ "$FAILURES" -ne 0 ]]; then
    printf 'BREAK_LOCATIONS_FAILED failure_count=%d check_count=%d\n' "$FAILURES" "$CHECKS"
    exit 1
fi
date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf 'FAILURE_COUNT=0 CHECK_COUNT=%d\n' "$CHECKS"
printf 'SUMMARY function file_line address label invalid_location cpp_namespace_overload cpp_ambiguous_locations\n'
exit 0
