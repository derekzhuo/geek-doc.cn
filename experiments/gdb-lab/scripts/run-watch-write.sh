#!/usr/bin/env bash
# GDB-028: watch 写入观察点定位「谁改了变量」实测脚本
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/watch-write"
SCEN="$CTX/scenarios"
BIN="$CTX/watchpoint_probe"
SRC="src/watchpoint_probe.c"
CFLAGS=(-g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer)
export CC="${CC:-gcc}"
export DEBUGINFOD_URLS=

printf '$ bash scripts/run-watch-write.sh\n'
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

EXITED='\[Inferior 1 \(process [0-9]+\) exited normally\]'
EMPTY_BP='No breakpoints, watchpoints, tracepoints, or catchpoints\.'

# 1. 硬件写观察点定位三个写入者，停在写入指令之后
run_gdb "$BIN" hw_write_traces 0 \
    -ex 'break bump_a' \
    -ex 'run counter' \
    -ex 'watch g_counter' \
    -ex 'info breakpoints' \
    -ex 'disassemble /m bump_a' \
    -ex 'continue' \
    -ex 'bt' \
    -ex 'info registers rip' \
    -ex 'p g_counter' \
    -ex 'continue' \
    -ex 'bt' \
    -ex 'continue' \
    -ex 'bt' \
    -ex 'continue'

assert_fixed hw_write_traces 'Hardware watchpoint 2: g_counter'
assert_count hw_write_traces '^2[[:space:]]+hw watchpoint[[:space:]]+keep[[:space:]]+y' 1
assert_count hw_write_traces 'Hardware watchpoint 2: g_counter' 4
assert_fixed hw_write_traces 'Old value = 0'
assert_fixed hw_write_traces 'New value = 3'
assert_fixed hw_write_traces 'Old value = 3'
assert_fixed hw_write_traces 'New value = 8'
assert_fixed hw_write_traces 'Old value = 8'
assert_fixed hw_write_traces 'New value = 7'
assert_count hw_write_traces '#0[[:space:]]+bump_a \(delta=3\)' 1
assert_count hw_write_traces '#0[[:space:]]+bump_b \(delta=2\)' 1
assert_count hw_write_traces '#0[[:space:]]+bump_c \(delta=1\)' 1
assert_contains hw_write_traces 'rip[[:space:]]+0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+ <bump_a\+28>'
assert_contains hw_write_traces '0x000055555555517f <\+22>:[[:space:]]+mov[[:space:]]+%eax,0x2e9b\(%rip\).*# 0x555555558020 <g_counter>'
assert_fixed hw_write_traces '0x0000555555555185 <+28>:	nop'
assert_fixed hw_write_traces '$1 = 3'
assert_fixed hw_write_traces 'COUNTER_FINAL=7 SINK=11'
assert_contains hw_write_traces "$EXITED"

# 2. 只读访问不触发 watch：两次 peek_counter 都报 Breakpoint 1，只有写入报 watchpoint 2
run_gdb "$BIN" read_does_not_trigger 0 \
    -ex 'break peek_counter' \
    -ex 'run counter' \
    -ex 'watch g_counter' \
    -ex 'continue' \
    -ex 'info breakpoints' \
    -ex 'p g_counter' \
    -ex 'continue' \
    -ex 'bt' \
    -ex 'continue' \
    -ex 'continue'

assert_fixed read_does_not_trigger 'Breakpoint 1, peek_counter ()'
assert_fixed read_does_not_trigger 'Old value = 3'
assert_fixed read_does_not_trigger 'New value = 8'
assert_count read_does_not_trigger '^2[[:space:]]+hw watchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+.*g_counter$' 1
assert_fixed read_does_not_trigger 'breakpoint already hit 1 time'
assert_fixed read_does_not_trigger '$1 = 8'
assert_count read_does_not_trigger 'Breakpoint 1, peek_counter \(\)' 2
assert_contains read_does_not_trigger '#0[[:space:]]+peek_counter \(\)'
assert_count read_does_not_trigger 'Hardware watchpoint 2: g_counter' 3
assert_fixed read_does_not_trigger 'Old value = 8'
assert_fixed read_does_not_trigger 'New value = 7'
assert_fixed read_does_not_trigger 'COUNTER_FINAL=7 SINK=11'
assert_contains read_does_not_trigger "$EXITED"

# 3. 禁用硬件观察点后 watch 退化为软件观察点，停止位置与 Old/New 一致
run_gdb "$BIN" software_watch_fallback 0 \
    -ex 'set can-use-hw-watchpoints 0' \
    -ex 'break bump_a' \
    -ex 'run counter' \
    -ex 'watch g_counter' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue'

assert_fixed software_watch_fallback 'Watchpoint 2: g_counter'
assert_count software_watch_fallback '^2[[:space:]]+watchpoint[[:space:]]+keep[[:space:]]+y' 1
assert_absent software_watch_fallback 'Hardware watchpoint 2:'
assert_count software_watch_fallback '^Watchpoint 2: g_counter$' 4
assert_fixed software_watch_fallback 'Old value = 0'
assert_fixed software_watch_fallback 'New value = 3'
assert_fixed software_watch_fallback 'Old value = 3'
assert_fixed software_watch_fallback 'New value = 8'
assert_fixed software_watch_fallback 'Old value = 8'
assert_fixed software_watch_fallback 'New value = 7'
assert_fixed software_watch_fallback 'COUNTER_FINAL=7 SINK=11'
assert_contains software_watch_fallback "$EXITED"

# 4. 局部变量离开块时观察点被自动删除（阴性对照：不能跨作用域继续盯)
run_gdb "$BIN" local_scope_deleted 0 \
    -ex 'break inner_scope' \
    -ex 'run scope' \
    -ex 'watch local' \
    -ex 'p &local' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_fixed local_scope_deleted 'Hardware watchpoint 2: local'
assert_contains local_scope_deleted 'p &local'
assert_count local_scope_deleted '^2[[:space:]]+hw watchpoint[[:space:]]+keep[[:space:]]+y' 2
assert_fixed local_scope_deleted 'Old value = 0'
assert_fixed local_scope_deleted 'New value = 100'
assert_fixed local_scope_deleted 'Old value = 100'
assert_fixed local_scope_deleted 'New value = 101'
assert_fixed local_scope_deleted 'Old value = 101'
assert_fixed local_scope_deleted 'New value = 102'
assert_fixed local_scope_deleted 'breakpoint already hit 3 times'
assert_fixed local_scope_deleted 'Watchpoint 2 deleted because the program has left the block in'
assert_fixed local_scope_deleted 'which its expression is valid.'
assert_count local_scope_deleted '^2[[:space:]]+hw watchpoint' 2
assert_fixed local_scope_deleted 'SCOPE_DONE sink=102'
assert_contains local_scope_deleted "$EXITED"

# 5. 变量尚未进入作用域时 watch 当场被拒（阴性对照）
run_gdb "$BIN" local_before_scope 0 \
    -ex 'break main' \
    -ex 'run scope' \
    -ex 'watch local' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_fixed local_before_scope 'No symbol "local" in current context.'
assert_count local_before_scope '^1[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 1
assert_absent local_before_scope '^2[[:space:]]+hw watchpoint'
assert_fixed local_before_scope 'SCOPE_DONE sink=102'
assert_contains local_before_scope "$EXITED"

# 6. 表达式观察点：每次停止重算表达式，硬件仍盯住底层地址
run_gdb "$BIN" expression_watch 0 \
    -ex 'break bump_a' \
    -ex 'run counter' \
    -ex 'watch g_counter + 1' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue'

assert_fixed expression_watch 'Hardware watchpoint 2: g_counter + 1'
assert_count expression_watch '^2[[:space:]]+hw watchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+.*g_counter \+ 1$' 1
assert_fixed expression_watch 'Old value = 1'
assert_fixed expression_watch 'New value = 4'
assert_fixed expression_watch 'Old value = 4'
assert_fixed expression_watch 'New value = 9'
assert_fixed expression_watch 'Old value = 9'
assert_fixed expression_watch 'New value = 8'
assert_fixed expression_watch 'COUNTER_FINAL=7 SINK=11'
assert_contains expression_watch "$EXITED"

# 7. 16 字节对象：GDB 自动拆成多个 8 字节硬件槽位
run_gdb "$BIN" wide_object_watch 0 \
    -ex 'break main' \
    -ex 'run big' \
    -ex 'watch g_big' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue'

assert_fixed wide_object_watch 'Hardware watchpoint 2: g_big'
assert_fixed wide_object_watch "Old value = '\\000' <repeats 15 times>"
assert_contains wide_object_watch 'New value = "\\a",'
assert_contains wide_object_watch ', "\\t"$'
assert_fixed wide_object_watch 'BIG_FINAL=7,9'
assert_contains wide_object_watch "$EXITED"

# 8. 五个 4 字节硬件观察点超过 4 个调试寄存器槽位：设置成功但 continue 被拒
run_gdb "$BIN" hw_slot_limit 0 \
    -ex 'break write_all_slots' \
    -ex 'run wide' \
    -ex 'watch g_slot0' \
    -ex 'watch g_slot1' \
    -ex 'watch g_slot2' \
    -ex 'watch g_slot3' \
    -ex 'watch g_slot4' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'delete 6' \
    -ex 'continue' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue'

assert_count hw_slot_limit 'Hardware watchpoint [2-6]: g_slot' 9
assert_count hw_slot_limit '^([2-6])[[:space:]]+hw watchpoint[[:space:]]+keep[[:space:]]+y' 9
assert_fixed hw_slot_limit 'Warning:'
assert_fixed hw_slot_limit 'Could not insert hardware watchpoint 6.'
assert_fixed hw_slot_limit 'Could not insert hardware breakpoints:'
assert_fixed hw_slot_limit 'You may have requested too many hardware breakpoints/watchpoints.'
assert_fixed hw_slot_limit 'Command aborted.'
assert_fixed hw_slot_limit 'Hardware watchpoint 2: g_slot0'
assert_fixed hw_slot_limit 'Hardware watchpoint 3: g_slot1'
assert_fixed hw_slot_limit 'Hardware watchpoint 4: g_slot2'
assert_fixed hw_slot_limit 'Hardware watchpoint 5: g_slot3'
assert_fixed hw_slot_limit 'WIDE_FINAL=1,2,3,4,5'
assert_contains hw_slot_limit "$EXITED"

# 9. 非法观察点表达式：当场报错且不建表项
run_gdb "$BIN" bad_watch_arguments 0 \
    -ex 'break main' \
    -ex 'run counter' \
    -ex 'watch no_such_global' \
    -ex 'watch' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_fixed bad_watch_arguments 'No symbol "no_such_global" in current context.'
assert_fixed bad_watch_arguments 'Argument required (expression to compute).'
assert_count bad_watch_arguments '^1[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 1
assert_absent bad_watch_arguments 'hw watchpoint'
assert_fixed bad_watch_arguments 'COUNTER_FINAL=7 SINK=11'
assert_contains bad_watch_arguments "$EXITED"

date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf '\nALL_WATCH_WRITE_ASSERTIONS checks=%d failures=%d\n' "$CHECKS" "$FAILURES"
exit "$FAILURES"
