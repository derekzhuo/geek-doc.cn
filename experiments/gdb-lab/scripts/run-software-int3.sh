#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/software-int3"
SCEN="$CTX/scenarios"
BIN="$CTX/swbreak_probe"
SRC="src/swbreak_probe.c"
ROCODE="$CTX/rocode.bin"
CFLAGS=(-g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer)
export CC="${CC:-gcc}"
export DEBUGINFOD_URLS=

printf '$ bash scripts/run-software-int3.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
uname -r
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

assert_trap_offset() {
    local name="$1" base rip
    base=$(sed -n 's/^TRAP_ADDR=0x\([0-9a-f]*\).*/\1/p' "$SCEN/$name.out" | head -n 1)
    rip=$(awk '/^rip[[:space:]]+0x/ { print $2; exit }' "$SCEN/$name.out" | sed 's/^0x//')
    if [[ -n "$base" && -n "$rip" ]] && (( 0x$rip - 0x$base == 1 )); then
        pass "$name rip=TRAP_ADDR+1"
    else
        fail "$name rip_offset base=$base rip=$rip"
    fi
}

COMMON=(-ex 'set pagination off' -ex 'set debuginfod enabled off' \
        -ex 'set confirm off' -ex 'set breakpoint pending off' \
        -ex 'set trace-commands on' \
        -ex 'source scripts/proc-byte.gdb')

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
printf '\nLINE_CALL=%s (breakpoint line inside run_code, after mmap)\n' "$LINE_CALL"
if [[ -z "$LINE_CALL" ]]; then
    printf 'LINE_EXTRACT_FAILED\n' >&2
    exit 1
fi

EXITED='\[Inferior 1 \(process [0-9]+\) exited normally\]'
EMPTY_BP='No breakpoints, watchpoints, tracepoints, or catchpoints\.'

# 1. default always-inserted=off: break at entry; at stop memory holds original byte
run_gdb "$BIN" entry_break_default 0 \
    -ex 'break *probe_single' \
    -ex 'info breakpoints' \
    -ex 'run single' \
    -ex 'info registers rip' \
    -ex 'p/x $rip == (unsigned long)&probe_single' \
    -ex 'x/4xb $rip' \
    -ex 'x/1i $rip' \
    -ex 'raw-byte (unsigned long)$rip' \
    -ex 'p/d $edi' \
    -ex 'p/x peek_byte((unsigned long)&probe_single)' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_contains entry_break_default '^Breakpoint 1 at 0x[0-9a-f]+: file src/swbreak_probe\.c, line 12\.$'
assert_count entry_break_default '^1[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+0x[0-9a-f]+ in probe_single at src/swbreak_probe\.c:12' 2
assert_contains entry_break_default '^Breakpoint 1, probe_single \(x=[0-9]+\) at src/swbreak_probe\.c:12'
assert_contains entry_break_default '^rip[[:space:]]+0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+ <probe_single>$'
assert_count entry_break_default '\$[1-9][0-9]* = 0x1$' 1
assert_contains entry_break_default '0xf3[[:space:]]+0x0f[[:space:]]+0x1e[[:space:]]+0xfa'
assert_contains entry_break_default '^=> 0x[0-9a-f]+ <probe_single>:	endbr64$'
assert_fixed entry_break_default 'RAW_BYTE=0xf3 ADDR=0x'
assert_count entry_break_default '\$[1-9][0-9]* = 7$' 1
assert_count entry_break_default '\$[1-9][0-9]* = 0xcc$' 1
assert_count entry_break_default 'breakpoint already hit 1 time' 1
assert_fixed entry_break_default 'PROBE_SINGLE=21'
assert_contains entry_break_default "$EXITED"
assert_absent entry_break_default 'Cannot insert'
assert_absent entry_break_default 'Cannot access memory'

# 2. always-inserted=on: raw /proc byte stays 0xCC, GDB x/p mask it, disable/delete restore
run_gdb "$BIN" entry_break_always_inserted 0 \
    -ex 'set breakpoint always-inserted on' \
    -ex 'break *probe_single' \
    -ex 'run single' \
    -ex 'info registers rip' \
    -ex 'p/x $rip == (unsigned long)&probe_single' \
    -ex 'x/4xb $rip' \
    -ex 'p/x *(unsigned char*)$rip' \
    -ex 'raw-byte (unsigned long)$rip' \
    -ex 'p/x peek_byte((unsigned long)$rip)' \
    -ex 'set $brk_addr = (unsigned long)$rip' \
    -ex 'stepi' \
    -ex 'info registers rip' \
    -ex 'raw-byte $brk_addr' \
    -ex 'disable 1' \
    -ex 'info breakpoints' \
    -ex 'raw-byte $brk_addr' \
    -ex 'p/x peek_byte($brk_addr)' \
    -ex 'enable 1' \
    -ex 'info breakpoints' \
    -ex 'raw-byte $brk_addr' \
    -ex 'p/x peek_byte($brk_addr)' \
    -ex 'delete 1' \
    -ex 'raw-byte $brk_addr' \
    -ex 'p/x peek_byte($brk_addr)' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_contains entry_break_always_inserted '^Breakpoint 1, probe_single \(x=[0-9]+\) at src/swbreak_probe\.c:12'
assert_count entry_break_always_inserted '\$[1-9][0-9]* = 0x1$' 1
assert_contains entry_break_always_inserted '0xf3[[:space:]]+0x0f[[:space:]]+0x1e[[:space:]]+0xfa'
assert_count entry_break_always_inserted '\$[1-9][0-9]* = 0xf3$' 3
assert_count entry_break_always_inserted '\$[1-9][0-9]* = 0xcc$' 2
assert_count entry_break_always_inserted 'RAW_BYTE=0xcc ADDR=' 3
assert_count entry_break_always_inserted 'RAW_BYTE=0xf3 ADDR=' 2
assert_contains entry_break_always_inserted '^rip[[:space:]]+0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+ <probe_single\+4>$'
assert_count entry_break_always_inserted '^1[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+n[[:space:]]+0x[0-9a-f]+ in probe_single' 1
assert_count entry_break_always_inserted '^1[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+0x[0-9a-f]+ in probe_single' 1
assert_count entry_break_always_inserted "$EMPTY_BP" 1
assert_fixed entry_break_always_inserted 'PROBE_SINGLE=21'
assert_contains entry_break_always_inserted "$EXITED"
assert_absent entry_break_always_inserted 'Cannot insert'
assert_absent entry_break_always_inserted 'Cannot access memory'

# 3. default: break probe_single skips prologue; stepi then continue re-inserts on second call
run_gdb "$BIN" twice_stepi_default_reinsert 0 \
    -ex 'break probe_single' \
    -ex 'run twice' \
    -ex 'p x' \
    -ex 'p/d $edi' \
    -ex 'info registers rip' \
    -ex 'p/x (unsigned long)$rip - (unsigned long)&probe_single' \
    -ex 'set $brk_addr = (unsigned long)$rip' \
    -ex 'raw-byte $brk_addr' \
    -ex 'x/4xb $brk_addr' \
    -ex 'stepi' \
    -ex 'info registers rip' \
    -ex 'raw-byte $brk_addr' \
    -ex 'continue' \
    -ex 'p x' \
    -ex 'continue'

assert_contains twice_stepi_default_reinsert '^Breakpoint 1 at 0x[0-9a-f]+: file src/swbreak_probe\.c, line 12\.$'
assert_count twice_stepi_default_reinsert '^Breakpoint 1, probe_single \(x=1\) at src/swbreak_probe\.c:12' 1
assert_count twice_stepi_default_reinsert '^Breakpoint 1, probe_single \(x=2\) at src/swbreak_probe\.c:12' 1
assert_count twice_stepi_default_reinsert '\$[1-9][0-9]* = 1$' 2
assert_count twice_stepi_default_reinsert '\$[1-9][0-9]* = 2$' 1
assert_count twice_stepi_default_reinsert '\$[1-9][0-9]* = 0xb$' 1
assert_contains twice_stepi_default_reinsert '0x8b[[:space:]]+0x55[[:space:]]+0xfc[[:space:]]+0x89'
assert_count twice_stepi_default_reinsert 'RAW_BYTE=0x8b ADDR=' 2
assert_count twice_stepi_default_reinsert '<probe_single\+11>$' 1
assert_count twice_stepi_default_reinsert '<probe_single\+14>$' 1
assert_fixed twice_stepi_default_reinsert 'TWICE_TOTAL=9'
assert_contains twice_stepi_default_reinsert "$EXITED"
assert_absent twice_stepi_default_reinsert 'Cannot insert'

# 4. always-inserted=on: after stepi the old breakpoint address carries 0xCC again
run_gdb "$BIN" twice_stepi_always_inserted 0 \
    -ex 'set breakpoint always-inserted on' \
    -ex 'break probe_single' \
    -ex 'run twice' \
    -ex 'p x' \
    -ex 'set $brk_addr = (unsigned long)$rip' \
    -ex 'raw-byte $brk_addr' \
    -ex 'stepi' \
    -ex 'info registers rip' \
    -ex 'raw-byte $brk_addr' \
    -ex 'continue' \
    -ex 'p x' \
    -ex 'raw-byte $brk_addr' \
    -ex 'continue'

assert_count twice_stepi_always_inserted '^Breakpoint 1, probe_single \(x=1\) at src/swbreak_probe\.c:12' 1
assert_count twice_stepi_always_inserted '^Breakpoint 1, probe_single \(x=2\) at src/swbreak_probe\.c:12' 1
assert_count twice_stepi_always_inserted '\$[1-9][0-9]* = 1$' 1
assert_count twice_stepi_always_inserted '\$[1-9][0-9]* = 2$' 1
assert_contains twice_stepi_always_inserted '^rip[[:space:]]+0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+ <probe_single\+14>$'
assert_count twice_stepi_always_inserted 'RAW_BYTE=0xcc ADDR=' 3
assert_absent twice_stepi_always_inserted 'RAW_BYTE=0x8b'
assert_fixed twice_stepi_always_inserted 'TWICE_TOTAL=9'
assert_contains twice_stepi_always_inserted "$EXITED"

# 5. disable keeps the entry with Enb=n and suppresses the second call
run_gdb "$BIN" disable_skips_second_call 0 \
    -ex 'break probe_single' \
    -ex 'run twice' \
    -ex 'p x' \
    -ex 'disable 1' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info breakpoints'

assert_count disable_skips_second_call '^Breakpoint 1, probe_single' 1
assert_count disable_skips_second_call '\$[1-9][0-9]* = 1$' 1
assert_count disable_skips_second_call '^1[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+n[[:space:]]+0x[0-9a-f]+ in probe_single at src/swbreak_probe\.c:12' 2
assert_count disable_skips_second_call 'breakpoint already hit 1 time' 2
assert_absent disable_skips_second_call 'probe_single \(x=2\)'
assert_fixed disable_skips_second_call 'TWICE_TOTAL=9'
assert_contains disable_skips_second_call "$EXITED"

# 6. default mode: disable then enable while stopped leaves original byte; continue re-arms
run_gdb "$BIN" disable_enable_default 0 \
    -ex 'break probe_single' \
    -ex 'run twice' \
    -ex 'p x' \
    -ex 'set $brk_addr = (unsigned long)$rip' \
    -ex 'disable 1' \
    -ex 'raw-byte $brk_addr' \
    -ex 'enable 1' \
    -ex 'raw-byte $brk_addr' \
    -ex 'continue' \
    -ex 'p x' \
    -ex 'raw-byte $brk_addr' \
    -ex 'continue'

assert_count disable_enable_default '^Breakpoint 1, probe_single \(x=1\) at src/swbreak_probe\.c:12' 1
assert_count disable_enable_default '^Breakpoint 1, probe_single \(x=2\) at src/swbreak_probe\.c:12' 1
assert_count disable_enable_default '\$[1-9][0-9]* = 1$' 1
assert_count disable_enable_default '\$[1-9][0-9]* = 2$' 1
assert_count disable_enable_default 'RAW_BYTE=0x8b ADDR=' 3
assert_absent disable_enable_default 'RAW_BYTE=0xcc'
assert_fixed disable_enable_default 'TWICE_TOTAL=9'
assert_contains disable_enable_default "$EXITED"

# 7. bare int3 in an rx page: SIGTRAP lands RIP one byte after the 0xCC
run_gdb "$BIN" trapcode_raw_int3_pc 0 \
    -ex 'run trapcode' \
    -ex 'info registers rip' \
    -ex 'x/1i $rip' \
    -ex 'x/7xb $rip-1' \
    -ex 'p/x $rip - 1' \
    -ex 'continue'

assert_contains trapcode_raw_int3_pc '^TRAP_ADDR=0x[0-9a-f]+ LEN=7$'
assert_fixed trapcode_raw_int3_pc 'Program received signal SIGTRAP, Trace/breakpoint trap.'
assert_contains trapcode_raw_int3_pc '^0x[0-9a-f]+ in \?\? \(\)$'
assert_contains trapcode_raw_int3_pc '^rip[[:space:]]+0x[0-9a-f]+'
assert_contains trapcode_raw_int3_pc 'mov[[:space:]]+\$0x2a,%eax'
assert_contains trapcode_raw_int3_pc '0xcc[[:space:]]+0xb8[[:space:]]+0x2a[[:space:]]+0x00[[:space:]]+0x00[[:space:]]+0x00[[:space:]]+0xc3'
assert_count trapcode_raw_int3_pc '\$[1-9][0-9]* = 0x[0-9a-f]+$' 1
assert_trap_offset trapcode_raw_int3_pc
assert_fixed trapcode_raw_int3_pc 'TRAP_RET=42'
assert_contains trapcode_raw_int3_pc "$EXITED"
assert_absent trapcode_raw_int3_pc 'Breakpoint'
assert_absent trapcode_raw_int3_pc 'Cannot insert'

# 8. MAP_SHARED read-only executable file: software breakpoint fails at continue
run_gdb "$BIN" shared_ro_break_fails 0 \
    -ex "break $SRC:$LINE_CALL" \
    -ex "run shared $ROCODE" \
    -ex 'set $addr = (unsigned long)code' \
    -ex 'p/x $addr' \
    -ex 'x/7xb $addr' \
    -ex 'info proc mappings' \
    -ex 'break *$addr' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info breakpoints'

assert_contains shared_ro_break_fails '^SHARED_ADDR=0x[0-9a-f]+ LEN=6$'
assert_contains shared_ro_break_fails '\$1 = 0x[0-9a-f]+'
assert_contains shared_ro_break_fails '0xb8[[:space:]]+0x2a[[:space:]]+0x00[[:space:]]+0x00[[:space:]]+0x00[[:space:]]+0xc3'
assert_contains shared_ro_break_fails '^[[:space:]]*0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+[[:space:]]+0x1000[[:space:]]+0x0[[:space:]]+r-xs[[:space:]]+.*rocode\.bin$'
assert_contains shared_ro_break_fails '^Breakpoint 2 at 0x[0-9a-f]+$'
assert_count shared_ro_break_fails '^2[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+0x[0-9a-f]+[[:space:]]*$' 2
assert_fixed shared_ro_break_fails 'Warning:'
assert_fixed shared_ro_break_fails 'Cannot insert breakpoint 2.'
assert_contains shared_ro_break_fails 'Cannot access memory at address 0x[0-9a-f]+'
assert_fixed shared_ro_break_fails 'Command aborted.'
assert_absent shared_ro_break_fails 'SHARED_RET'
assert_absent shared_ro_break_fails 'exited normally'

# 9. same r-xs page: hbreak contrast stops at entry and returns 42
run_gdb "$BIN" shared_ro_hbreak_contrast 0 \
    -ex "break $SRC:$LINE_CALL" \
    -ex "run shared $ROCODE" \
    -ex 'set $addr = (unsigned long)code' \
    -ex 'p/x $addr' \
    -ex 'info proc mappings' \
    -ex 'hbreak *$addr' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info registers rip' \
    -ex 'p/x $rip == $addr' \
    -ex 'continue'

assert_contains shared_ro_hbreak_contrast '^SHARED_ADDR=0x[0-9a-f]+ LEN=6$'
assert_contains shared_ro_hbreak_contrast '^[[:space:]]*0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+[[:space:]]+0x1000[[:space:]]+0x0[[:space:]]+r-xs[[:space:]]+.*rocode\.bin$'
assert_contains shared_ro_hbreak_contrast 'Hardware assisted breakpoint 2 at 0x[0-9a-f]+$'
assert_count shared_ro_hbreak_contrast '^2[[:space:]]+hw breakpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+0x[0-9a-f]+[[:space:]]*$' 1
assert_contains shared_ro_hbreak_contrast '^Breakpoint 2, 0x[0-9a-f]+ in \?\? \(\)$'
assert_contains shared_ro_hbreak_contrast '^rip[[:space:]]+0x[0-9a-f]+'
assert_count shared_ro_hbreak_contrast '\$[1-9][0-9]* = 0x1$' 1
assert_fixed shared_ro_hbreak_contrast 'SHARED_RET=42'
assert_contains shared_ro_hbreak_contrast "$EXITED"
assert_absent shared_ro_hbreak_contrast 'Cannot insert'
assert_absent shared_ro_hbreak_contrast 'Cannot access memory'

# 10. private anonymous mapping mprotect to r-x: software breakpoint still inserts 0xCC
run_gdb "$BIN" anonrx_break_succeeds 0 \
    -ex 'set breakpoint always-inserted on' \
    -ex "break $SRC:$LINE_CALL" \
    -ex "run anonrx $ROCODE" \
    -ex 'set $addr = (unsigned long)code' \
    -ex 'p/x $addr' \
    -ex 'x/7xb $addr' \
    -ex 'info proc mappings' \
    -ex 'break *$addr' \
    -ex 'continue' \
    -ex 'info registers rip' \
    -ex 'p/x $rip == $addr' \
    -ex 'raw-byte (unsigned long)$addr' \
    -ex 'p/x peek_byte((unsigned long)$addr)' \
    -ex 'info breakpoints' \
    -ex 'stepi' \
    -ex 'raw-byte (unsigned long)$addr' \
    -ex 'continue'

assert_contains anonrx_break_succeeds '^ANONRX_ADDR=0x[0-9a-f]+ LEN=6$'
assert_contains anonrx_break_succeeds '0xb8[[:space:]]+0x2a[[:space:]]+0x00[[:space:]]+0x00[[:space:]]+0x00[[:space:]]+0xc3'
assert_contains anonrx_break_succeeds '^[[:space:]]*0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+[[:space:]]+0x1000[[:space:]]+0x0[[:space:]]+r-xp[[:space:]]*$'
assert_contains anonrx_break_succeeds '^Breakpoint 2 at 0x[0-9a-f]+$'
assert_contains anonrx_break_succeeds '^Breakpoint 2, 0x[0-9a-f]+ in \?\? \(\)$'
assert_contains anonrx_break_succeeds '^rip[[:space:]]+0x[0-9a-f]+'
assert_count anonrx_break_succeeds '\$[1-9][0-9]* = 0x1$' 1
assert_count anonrx_break_succeeds 'RAW_BYTE=0xcc ADDR=' 2
assert_count anonrx_break_succeeds '\$[1-9][0-9]* = 0xcc$' 1
assert_contains anonrx_break_succeeds '^2[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+0x[0-9a-f]+[[:space:]]*$'
assert_contains anonrx_break_succeeds '^ANONRX_RET=42$'
assert_contains anonrx_break_succeeds "$EXITED"
assert_absent anonrx_break_succeeds 'Cannot insert'
assert_absent anonrx_break_succeeds 'Cannot access memory'

# 11. private file mapping (MAP_PRIVATE) r-x: software breakpoint inserts via private page
run_gdb "$BIN" privfile_break_succeeds 0 \
    -ex 'set breakpoint always-inserted on' \
    -ex "break $SRC:$LINE_CALL" \
    -ex "run privfile $ROCODE" \
    -ex 'set $addr = (unsigned long)code' \
    -ex 'p/x $addr' \
    -ex 'x/7xb $addr' \
    -ex 'info proc mappings' \
    -ex 'break *$addr' \
    -ex 'continue' \
    -ex 'info registers rip' \
    -ex 'p/x $rip == $addr' \
    -ex 'raw-byte (unsigned long)$addr' \
    -ex 'continue'

assert_contains privfile_break_succeeds '^PRIVFILE_ADDR=0x[0-9a-f]+ LEN=6$'
assert_contains privfile_break_succeeds '0xb8[[:space:]]+0x2a[[:space:]]+0x00[[:space:]]+0x00[[:space:]]+0x00[[:space:]]+0xc3'
assert_contains privfile_break_succeeds '^[[:space:]]*0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+[[:space:]]+0x1000[[:space:]]+0x0[[:space:]]+r-xp[[:space:]]+.*rocode\.bin$'
assert_contains privfile_break_succeeds '^Breakpoint 2 at 0x[0-9a-f]+$'
assert_contains privfile_break_succeeds '^Breakpoint 2, 0x[0-9a-f]+ in \?\? \(\)$'
assert_contains privfile_break_succeeds '^rip[[:space:]]+0x[0-9a-f]+'
assert_count privfile_break_succeeds '\$[1-9][0-9]* = 0x1$' 1
assert_count privfile_break_succeeds 'RAW_BYTE=0xcc ADDR=' 1
assert_contains privfile_break_succeeds '^PRIVFILE_RET=42$'
assert_contains privfile_break_succeeds "$EXITED"
assert_absent privfile_break_succeeds 'Cannot insert'
assert_absent privfile_break_succeeds 'Cannot access memory'

FILE_HEX=$(od -An -tx1 -N6 "$ROCODE" | tr -d ' \n')
if [[ "$FILE_HEX" == "b82a000000c3" ]]; then
    pass "privfile backing file unchanged=$FILE_HEX"
else
    fail "privfile backing file expected=b82a000000c3 actual=$FILE_HEX"
fi

# 12. break *0x0 is accepted at setup; insertion fails at run/continue
run_gdb "$BIN" null_address_break_delayed 0 \
    -ex 'break *0x0' \
    -ex 'info breakpoints' \
    -ex 'run single' \
    -ex 'info breakpoints'

assert_fixed null_address_break_delayed 'Breakpoint 1 at 0x0'
assert_count null_address_break_delayed '^1[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+0x0000000000000000[[:space:]]*$' 2
assert_fixed null_address_break_delayed 'Warning:'
assert_fixed null_address_break_delayed 'Cannot insert breakpoint 1.'
assert_fixed null_address_break_delayed 'Cannot access memory at address 0x0'
assert_absent null_address_break_delayed 'PROBE_SINGLE'
assert_absent null_address_break_delayed 'exited normally'
assert_absent null_address_break_delayed 'Breakpoint 1,'

# 13. bad break arguments: unknown symbol, out-of-range line, bare break
run_gdb "$BIN" bad_break_arguments 0 \
    -ex 'break no_such_function' \
    -ex 'break src/swbreak_probe.c:99999' \
    -ex 'break' \
    -ex 'info breakpoints'

assert_fixed bad_break_arguments 'Function "no_such_function" not defined.'
assert_fixed bad_break_arguments 'No line 99999 in file "src/swbreak_probe.c".'
assert_fixed bad_break_arguments 'No default breakpoint address now.'
assert_count bad_break_arguments "$EMPTY_BP" 1
assert_absent bad_break_arguments 'Breakpoint [0-9]+ at'

date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf '\nALL_SOFTWARE_INT3_ASSERTIONS checks=%d failures=%d\n' "$CHECKS" "$FAILURES"
exit "$FAILURES"
