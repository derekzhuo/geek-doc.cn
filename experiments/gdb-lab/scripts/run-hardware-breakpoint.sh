#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/hbreak-probe"
SCEN="$CTX/scenarios"
BIN="$CTX/hbreak_probe"
SRC="src/hbreak_probe.c"
ROCODE="$CTX/rocode.bin"
CFLAGS=(-g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer)
export CC="${CC:-gcc}"
export DEBUGINFOD_URLS=

printf '$ bash scripts/run-hardware-breakpoint.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release
printf 'CFLAGS=%s\n' "${CFLAGS[*]}"

rm -rf "$CTX"
mkdir -p "$SCEN"
"$CC" "${CFLAGS[@]}" -o "$BIN" "$SRC" || {
    printf 'COMPILE_FAILED src=%s\n' "$SRC" >&2
    exit 1
}
if [[ ! -x "$BIN" ]]; then
    printf 'COMPILE_DID_NOT_PRODUCE_EXECUTABLE\n' >&2
    exit 1
fi

FAILURES=0
CHECKS=0

fail() {
    printf 'ASSERT_FAILED %s\n' "$1"
    FAILURES=$((FAILURES + 1))
}

pass() {
    CHECKS=$((CHECKS + 1))
    printf 'ASSERT_OK %s\n' "$1"
}

assert_contains() {
    local name="$1" pattern="$2"
    if grep -Eq -- "$pattern" "$SCEN/$name.out"; then
        pass "$name contains=$pattern"
    else
        fail "$name missing_regex=$pattern"
    fi
}

assert_fixed() {
    local name="$1" text="$2"
    if grep -Fq -- "$text" "$SCEN/$name.out"; then
        pass "$name fixed=$text"
    else
        fail "$name missing_text=$text"
    fi
}

assert_absent() {
    local name="$1" pattern="$2"
    if grep -Eq -- "$pattern" "$SCEN/$name.out"; then
        fail "$name unexpected_regex=$pattern"
    else
        pass "$name absent=$pattern"
    fi
}

assert_count() {
    local name="$1" pattern="$2" expected="$3" count
    count=$( { grep -Eo -- "$pattern" "$SCEN/$name.out" || true; } | wc -l | tr -d ' ')
    if [[ "$count" -eq "$expected" ]]; then
        pass "$name count=$expected pattern=$pattern"
    else
        fail "$name count expected=$expected actual=$count pattern=$pattern"
    fi
}

COMMON=(-ex 'set pagination off' -ex 'set debuginfod enabled off' \
        -ex 'set confirm off' -ex 'set breakpoint pending off' \
        -ex 'set trace-commands on')

run_gdb() {
    local bin="$1" name="$2" expected_rc="$3"
    shift 3
    local out="$SCEN/$name.out"
    local -a gdb_cmd=(gdb)
    if command -v stdbuf >/dev/null 2>&1; then
        gdb_cmd=(stdbuf -o0 -e0 gdb)
    fi
    printf '\n===== SCENARIO %s =====\n' "$name"
    printf '$ gdb -q -nx -batch %s' "$bin"
    printf ' %q' "$@"
    printf '\n'
    "${gdb_cmd[@]}" -q -nx -batch "$bin" "${COMMON[@]}" "$@" 2>&1 | tee "$out"
    local rc=${PIPESTATUS[0]}
    printf '[gdb_exit=%d]\n' "$rc"
    printf '%s\n' "$rc" > "$SCEN/$name.rc"
    if [[ "$rc" -eq "$expected_rc" ]]; then
        pass "$name gdb_exit=$rc"
    else
        fail "$name gdb_exit expected=$expected_rc actual=$rc"
    fi
}

printf '\n--- %s ---\n' "$SRC"
nl -ba "$SRC"

LINE_CALL=$(awk '/int result = code_fn\(\);/ { print NR; exit }' "$SRC")
printf '\nLINE_CALL=%s (breakpoint line inside run_rocode, after mmap)\n' "$LINE_CALL"
if [[ -z "$LINE_CALL" ]]; then
    printf 'LINE_EXTRACT_FAILED\n' >&2
    exit 1
fi

EMPTY_BP='No breakpoints, watchpoints, tracepoints, or catchpoints.'
EXITED='\[Inferior 1 \(process [0-9]+\) exited normally\]'

# 1. hbreak before run: current target is the executable file, no hardware support
run_gdb "$BIN" pre_run_hbreak_unsupported 0 \
    -ex 'hbreak probe_single' \
    -ex 'info breakpoints' \
    -ex 'run single'

assert_fixed pre_run_hbreak_unsupported 'No hardware breakpoint support in the target.'
assert_count pre_run_hbreak_unsupported 'No hardware breakpoint support in the target\.' 1
assert_fixed pre_run_hbreak_unsupported '+hbreak probe_single'
assert_count pre_run_hbreak_unsupported 'Hardware assisted breakpoint' 0
assert_count pre_run_hbreak_unsupported 'No breakpoints, watchpoints, tracepoints, or catchpoints.' 1
assert_fixed pre_run_hbreak_unsupported 'PROBE_SINGLE=21'
assert_contains pre_run_hbreak_unsupported "$EXITED"

# 2. after start, hbreak on a function succeeds, hits and shows hw breakpoint keep y
run_gdb "$BIN" fn_hbreak_hit 0 \
    -ex 'start single' \
    -ex 'hbreak probe_single' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'p x' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_fixed fn_hbreak_hit '+start single'
assert_contains fn_hbreak_hit 'Temporary breakpoint 1, main \(argc=2, argv=0x[0-9a-f]+\) at src/hbreak_probe\.c:'
assert_contains fn_hbreak_hit 'Hardware assisted breakpoint 2 at 0x[0-9a-f]+: file src/hbreak_probe\.c, line 19\.'
assert_count fn_hbreak_hit '^2[[:space:]]+hw breakpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+0x[0-9a-f]+ in probe_single at src/hbreak_probe\.c:19' 2
assert_contains fn_hbreak_hit '^Breakpoint 2, probe_single \(x=7\) at src/hbreak_probe\.c:19'
assert_fixed fn_hbreak_hit '$1 = 7'
assert_count fn_hbreak_hit 'breakpoint already hit 1 time' 1
assert_fixed fn_hbreak_hit 'PROBE_SINGLE=21'
assert_contains fn_hbreak_hit "$EXITED"
assert_absent fn_hbreak_hit 'Hardware assisted breakpoint 2,'
assert_absent fn_hbreak_hit 'Cannot insert'
assert_absent fn_hbreak_hit 'Cannot access memory'

# 3. software breakpoint control at the same function
run_gdb "$BIN" fn_break_control 0 \
    -ex 'break probe_single' \
    -ex 'info breakpoints' \
    -ex 'run single' \
    -ex 'p x' \
    -ex 'continue'

assert_contains fn_break_control '^Breakpoint 1 at 0x[0-9a-f]+: file src/hbreak_probe\.c, line 19\.'
assert_count fn_break_control '^1[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+0x[0-9a-f]+ in probe_single at src/hbreak_probe\.c:19' 1
assert_contains fn_break_control '^Breakpoint 1, probe_single \(x=7\) at src/hbreak_probe\.c:19'
assert_fixed fn_break_control '$1 = 7'
assert_fixed fn_break_control 'PROBE_SINGLE=21'
assert_contains fn_break_control "$EXITED"
assert_absent fn_break_control 'hw breakpoint'
assert_absent fn_break_control 'Hardware assisted'

# 4. five hbreak requests on a running inferior: the fifth fails at insertion
run_gdb "$BIN" slots_limit 0 \
    -ex 'start slots' \
    -ex 'hbreak slot_one' \
    -ex 'hbreak slot_two' \
    -ex 'hbreak slot_three' \
    -ex 'hbreak slot_four' \
    -ex 'hbreak slot_five' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info breakpoints'

assert_fixed slots_limit '+start slots'
assert_count slots_limit '^Hardware assisted breakpoint [0-9]+ at 0x[0-9a-f]+: file src/hbreak_probe\.c, line 1[2-6]\.' 5
assert_count slots_limit '^[0-9]+[[:space:]]+hw breakpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+0x[0-9a-f]+ in slot_(one|two|three|four|five) at src/hbreak_probe\.c:1[2-6]' 10
assert_fixed slots_limit 'Warning:'
assert_fixed slots_limit 'Cannot insert hardware breakpoint 6.'
assert_fixed slots_limit 'Could not insert hardware breakpoints:'
assert_fixed slots_limit 'You may have requested too many hardware breakpoints/watchpoints.'
assert_fixed slots_limit 'Command aborted.'
assert_absent slots_limit 'SLOTS_TOTAL'
assert_absent slots_limit 'Breakpoint 2, slot_one'
assert_absent slots_limit 'exited normally'

# 5. delete one hw breakpoint, then the same slot accepts a new hbreak
run_gdb "$BIN" slots_release 0 \
    -ex 'start slots' \
    -ex 'hbreak slot_one' \
    -ex 'hbreak slot_two' \
    -ex 'hbreak slot_three' \
    -ex 'hbreak slot_four' \
    -ex 'delete 2' \
    -ex 'hbreak slot_five' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue'

assert_contains slots_release 'Hardware assisted breakpoint 6 at 0x[0-9a-f]+: file src/hbreak_probe\.c, line 16\.'
assert_count slots_release '^[0-9]+[[:space:]]+hw breakpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+0x[0-9a-f]+ in slot_(two|three|four|five) at src/hbreak_probe\.c:1[3-6]' 4
assert_absent slots_release 'in slot_one'
assert_contains slots_release '^Breakpoint 3, slot_two \(x=1\) at src/hbreak_probe\.c:13'
assert_contains slots_release '^Breakpoint 4, slot_three \(x=1\) at src/hbreak_probe\.c:14'
assert_contains slots_release '^Breakpoint 5, slot_four \(x=1\) at src/hbreak_probe\.c:15'
assert_contains slots_release '^Breakpoint 6, slot_five \(x=1\) at src/hbreak_probe\.c:16'
assert_absent slots_release 'Breakpoint 2, slot_one'
assert_fixed slots_release 'SLOTS_TOTAL=20'
assert_contains slots_release "$EXITED"
assert_absent slots_release 'Could not insert hardware breakpoints'

# 6. disable / enable / delete display on one hw breakpoint
run_gdb "$BIN" hw_disable_enable_delete 0 \
    -ex 'start single' \
    -ex 'hbreak probe_single' \
    -ex 'info breakpoints' \
    -ex 'disable 2' \
    -ex 'info breakpoints' \
    -ex 'enable 2' \
    -ex 'info breakpoints' \
    -ex 'delete 2' \
    -ex 'info breakpoints'

assert_count hw_disable_enable_delete '^2[[:space:]]+hw breakpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+0x[0-9a-f]+ in probe_single at src/hbreak_probe\.c:19' 2
assert_count hw_disable_enable_delete '^2[[:space:]]+hw breakpoint[[:space:]]+keep[[:space:]]+n[[:space:]]+0x[0-9a-f]+ in probe_single at src/hbreak_probe\.c:19' 1
assert_fixed hw_disable_enable_delete '+disable 2'
assert_fixed hw_disable_enable_delete '+enable 2'
assert_fixed hw_disable_enable_delete '+delete 2'
assert_count hw_disable_enable_delete 'No breakpoints, watchpoints, tracepoints, or catchpoints.' 1
assert_absent hw_disable_enable_delete 'No breakpoint number 2'

# 7. disabling one hw breakpoint frees its register for a fifth hbreak
run_gdb "$BIN" hw_disable_frees_slot 0 \
    -ex 'start slots' \
    -ex 'hbreak slot_one' \
    -ex 'hbreak slot_two' \
    -ex 'hbreak slot_three' \
    -ex 'hbreak slot_four' \
    -ex 'disable 2' \
    -ex 'hbreak slot_five' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'info breakpoints' \
    -ex 'enable 2' \
    -ex 'info breakpoints' \
    -ex 'delete breakpoints' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_count hw_disable_frees_slot '^2[[:space:]]+hw breakpoint[[:space:]]+keep[[:space:]]+n[[:space:]]+0x[0-9a-f]+ in slot_one at src/hbreak_probe\.c:12' 1
assert_count hw_disable_frees_slot '^2[[:space:]]+hw breakpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+0x[0-9a-f]+ in slot_one at src/hbreak_probe\.c:12' 1
assert_contains hw_disable_frees_slot 'Hardware assisted breakpoint 6 at 0x[0-9a-f]+: file src/hbreak_probe\.c, line 16\.'
assert_contains hw_disable_frees_slot '^Breakpoint 3, slot_two \(x=1\)'
assert_contains hw_disable_frees_slot '^Breakpoint 4, slot_three \(x=1\)'
assert_contains hw_disable_frees_slot '^Breakpoint 5, slot_four \(x=1\)'
assert_contains hw_disable_frees_slot '^Breakpoint 6, slot_five \(x=1\)'
assert_absent hw_disable_frees_slot 'Breakpoint 2, slot_one'
assert_count hw_disable_frees_slot 'breakpoint already hit 1 time' 8
assert_fixed hw_disable_frees_slot 'SLOTS_TOTAL=20'
assert_contains hw_disable_frees_slot "$EXITED"
assert_absent hw_disable_frees_slot 'Could not insert hardware breakpoints'

# 8. read-only mmap code: software breakpoint cannot be inserted
run_gdb "$BIN" rocode_sw_break_fails 0 \
    -ex "break $SRC:$LINE_CALL" \
    -ex "run rocode $ROCODE" \
    -ex 'set $roaddr = (unsigned long)code' \
    -ex 'p/x $roaddr' \
    -ex 'x/6xb $roaddr' \
    -ex 'break *$roaddr' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info breakpoints'

assert_contains rocode_sw_break_fails '^ROCODE_ADDR=0x[0-9a-f]+ LEN=6$'
assert_contains rocode_sw_break_fails '\$1 = 0x[0-9a-f]+'
assert_contains rocode_sw_break_fails '0xb8[[:space:]]+0x2a[[:space:]]+0x00[[:space:]]+0x00[[:space:]]+0x00[[:space:]]+0xc3'
assert_contains rocode_sw_break_fails '^Breakpoint 2 at 0x[0-9a-f]+$'
assert_count rocode_sw_break_fails '^2[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+0x[0-9a-f]+[[:space:]]*$' 2
assert_fixed rocode_sw_break_fails 'Warning:'
assert_fixed rocode_sw_break_fails 'Cannot insert breakpoint 2.'
assert_contains rocode_sw_break_fails 'Cannot access memory at address 0x[0-9a-f]+'
assert_fixed rocode_sw_break_fails 'Command aborted.'
assert_absent rocode_sw_break_fails 'ROCODE_RET'
assert_absent rocode_sw_break_fails 'exited normally'

# 9. read-only mmap code: hardware breakpoint hits without writing memory
run_gdb "$BIN" rocode_hbreak_hits 0 \
    -ex "break $SRC:$LINE_CALL" \
    -ex "run rocode $ROCODE" \
    -ex 'set $roaddr = (unsigned long)code' \
    -ex 'p/x $roaddr' \
    -ex 'x/6xb $roaddr' \
    -ex 'hbreak *$roaddr' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info registers rip' \
    -ex 'p/x $rip == (long)$roaddr' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_contains rocode_hbreak_hits '^ROCODE_ADDR=0x[0-9a-f]+ LEN=6$'
assert_contains rocode_hbreak_hits '\$1 = 0x[0-9a-f]+'
assert_contains rocode_hbreak_hits '0xb8[[:space:]]+0x2a[[:space:]]+0x00[[:space:]]+0x00[[:space:]]+0x00[[:space:]]+0xc3'
assert_contains rocode_hbreak_hits 'Hardware assisted breakpoint 2 at 0x[0-9a-f]+$'
assert_count rocode_hbreak_hits '^2[[:space:]]+hw breakpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+0x[0-9a-f]+[[:space:]]*$' 2
assert_contains rocode_hbreak_hits '^Breakpoint 2, 0x[0-9a-f]+ in \?\? \(\)$'
assert_contains rocode_hbreak_hits '^rip[[:space:]]+0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+'
assert_fixed rocode_hbreak_hits '$2 = 0x1'
assert_count rocode_hbreak_hits 'breakpoint already hit 1 time' 3
assert_fixed rocode_hbreak_hits 'ROCODE_RET=42'
assert_contains rocode_hbreak_hits "$EXITED"
assert_absent rocode_hbreak_hits 'Cannot insert'
assert_absent rocode_hbreak_hits 'Cannot access memory'

# 10. bad hbreak arguments: unknown symbol, out-of-range line, no default address
run_gdb "$BIN" hw_bad_arguments 0 \
    -ex 'hbreak no_such_function' \
    -ex 'info breakpoints' \
    -ex 'hbreak src/hbreak_probe.c:99999' \
    -ex 'hbreak' \
    -ex 'info breakpoints'

assert_fixed hw_bad_arguments 'Function "no_such_function" not defined.'
assert_fixed hw_bad_arguments 'No line 99999 in file "src/hbreak_probe.c".'
assert_fixed hw_bad_arguments 'No default breakpoint address now.'
assert_count hw_bad_arguments 'No breakpoints, watchpoints, tracepoints, or catchpoints.' 2
assert_absent hw_bad_arguments 'Hardware assisted breakpoint'
assert_absent hw_bad_arguments 'hw breakpoint'

# 11. hbreak at address 0 is accepted without touching memory, and never fires
run_gdb "$BIN" hw_zero_address_never_fires 0 \
    -ex 'start single' \
    -ex 'hbreak *0x0' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_fixed hw_zero_address_never_fires 'Hardware assisted breakpoint 2 at 0x0'
assert_count hw_zero_address_never_fires '^2[[:space:]]+hw breakpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+0x0000000000000000[[:space:]]*$' 1
assert_fixed hw_zero_address_never_fires '+continue'
assert_fixed hw_zero_address_never_fires 'PROBE_SINGLE=21'
assert_contains hw_zero_address_never_fires "$EXITED"
assert_absent hw_zero_address_never_fires 'Breakpoint 2,'

date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf '\nALL_HARDWARE_BREAKPOINT_ASSERTIONS checks=%d failures=%d\n' "$CHECKS" "$FAILURES"
exit "$FAILURES"
