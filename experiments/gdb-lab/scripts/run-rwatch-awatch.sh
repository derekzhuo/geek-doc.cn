#!/usr/bin/env bash
# GDB-029: rwatch、awatch 与读写观察点的区别实测脚本
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/rwatch-awatch"
SCEN="$CTX/scenarios"
BIN="$CTX/watchpoint_probe"
SRC="src/watchpoint_probe.c"
CFLAGS=(-g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer)
export CC="${CC:-gcc}"
export DEBUGINFOD_URLS=

printf '$ bash scripts/run-rwatch-awatch.sh\n'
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

# 1. rwatch 只读不写：3 次序列内读 + 1 次 main 的 printf 读，停在读指令之后
run_gdb "$BIN" rwatch_reads_only 0 \
    -ex 'break rw_sequence' \
    -ex 'run rw' \
    -ex 'rwatch g_probe' \
    -ex 'info breakpoints' \
    -ex 'disassemble /m rw_sequence' \
    -ex 'continue' \
    -ex 'info registers rip' \
    -ex 'continue' \
    -ex 'info registers rip' \
    -ex 'continue' \
    -ex 'info registers rip' \
    -ex 'continue' \
    -ex 'continue'

assert_fixed rwatch_reads_only 'Hardware read watchpoint 2: g_probe'
assert_count rwatch_reads_only '^2[[:space:]]+read watchpoint[[:space:]]+keep[[:space:]]+y' 1
assert_count rwatch_reads_only 'Hardware read watchpoint 2: g_probe' 5
assert_contains rwatch_reads_only '0x0000555555555210 <\+8>:[[:space:]]+movl[[:space:]]+\$0xb,0x2e0a\(%rip\).*# 0x555555558024 <g_probe>'
assert_contains rwatch_reads_only '0x000055555555521a <\+18>:[[:space:]]+mov[[:space:]]+0x2e04\(%rip\),%eax.*# 0x555555558024 <g_probe>'
assert_contains rwatch_reads_only '0x0000555555555220 <\+24>:[[:space:]]+mov[[:space:]]+%eax,0x2e2a\(%rip\).*# 0x555555558050 <sink>'
assert_fixed rwatch_reads_only 'Value = 11'
assert_fixed rwatch_reads_only 'Value = 22'
assert_count rwatch_reads_only '^Value = 33$' 2
assert_contains rwatch_reads_only 'rip[[:space:]]+0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+ <rw_sequence\+24>'
assert_contains rwatch_reads_only 'rip[[:space:]]+0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+ <rw_sequence\+46>'
assert_contains rwatch_reads_only 'rip[[:space:]]+0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+ <rw_sequence\+76>'
assert_absent rwatch_reads_only 'Old value ='
assert_absent rwatch_reads_only 'New value ='
assert_fixed rwatch_reads_only 'RW_FINAL=33 SINK=66'
assert_contains rwatch_reads_only "$EXITED"

# 2. awatch 读写都停：3 次写 + 4 次读，停止位置与写/读指令一一对应
run_gdb "$BIN" awatch_reads_and_writes 0 \
    -ex 'break rw_sequence' \
    -ex 'run rw' \
    -ex 'awatch g_probe' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info registers rip' \
    -ex 'continue' \
    -ex 'info registers rip' \
    -ex 'continue' \
    -ex 'info registers rip' \
    -ex 'continue' \
    -ex 'info registers rip' \
    -ex 'continue' \
    -ex 'info registers rip' \
    -ex 'continue' \
    -ex 'info registers rip' \
    -ex 'continue' \
    -ex 'continue'

assert_fixed awatch_reads_and_writes 'Hardware access (read/write) watchpoint 2: g_probe'
assert_count awatch_reads_and_writes '^2[[:space:]]+acc watchpoint[[:space:]]+keep[[:space:]]+y' 1
assert_count awatch_reads_and_writes 'Hardware access \(read/write\) watchpoint 2: g_probe' 8
assert_count awatch_reads_and_writes '^Old value = ' 3
assert_count awatch_reads_and_writes '^New value = ' 3
assert_fixed awatch_reads_and_writes 'Old value = 0'
assert_fixed awatch_reads_and_writes 'New value = 11'
assert_fixed awatch_reads_and_writes 'Old value = 11'
assert_fixed awatch_reads_and_writes 'New value = 22'
assert_fixed awatch_reads_and_writes 'Old value = 22'
assert_fixed awatch_reads_and_writes 'New value = 33'
assert_count awatch_reads_and_writes '^Value = 11$' 1
assert_count awatch_reads_and_writes '^Value = 22$' 1
assert_count awatch_reads_and_writes '^Value = 33$' 2
assert_contains awatch_reads_and_writes 'rip[[:space:]]+0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+ <rw_sequence\+18>'
assert_contains awatch_reads_and_writes 'rip[[:space:]]+0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+ <rw_sequence\+24>'
assert_contains awatch_reads_and_writes 'rip[[:space:]]+0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+ <rw_sequence\+40>'
assert_contains awatch_reads_and_writes 'rip[[:space:]]+0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+ <rw_sequence\+46>'
assert_contains awatch_reads_and_writes 'rip[[:space:]]+0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+ <rw_sequence\+70>'
assert_contains awatch_reads_and_writes 'rip[[:space:]]+0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+ <rw_sequence\+76>'
assert_fixed awatch_reads_and_writes 'RW_FINAL=33 SINK=66'
assert_contains awatch_reads_and_writes "$EXITED"

# 3. watch 只写基线：同一 g_probe 序列只停 3 次，不在任何读指令处停
run_gdb "$BIN" watch_write_only_control 0 \
    -ex 'break rw_sequence' \
    -ex 'run rw' \
    -ex 'watch g_probe' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info registers rip' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue'

assert_fixed watch_write_only_control 'Hardware watchpoint 2: g_probe'
assert_count watch_write_only_control '^2[[:space:]]+hw watchpoint[[:space:]]+keep[[:space:]]+y' 1
assert_count watch_write_only_control 'Hardware watchpoint 2: g_probe' 4
assert_fixed watch_write_only_control 'Old value = 0'
assert_fixed watch_write_only_control 'New value = 11'
assert_fixed watch_write_only_control 'Old value = 11'
assert_fixed watch_write_only_control 'New value = 22'
assert_fixed watch_write_only_control 'Old value = 22'
assert_fixed watch_write_only_control 'New value = 33'
assert_contains watch_write_only_control 'rip[[:space:]]+0x[0-9a-f]+[[:space:]]+0x[0-9a-f]+ <rw_sequence\+18>'
assert_absent watch_write_only_control '^Value = '
assert_fixed watch_write_only_control 'RW_FINAL=33 SINK=66'
assert_contains watch_write_only_control "$EXITED"

# 4. 调试器自身的 p 读内存不触发 rwatch，只有 inferior 执行读指令才触发
run_gdb "$BIN" debugger_read_not_counted 0 \
    -ex 'break rw_sequence' \
    -ex 'run rw' \
    -ex 'rwatch g_probe' \
    -ex 'p g_probe' \
    -ex 'p g_probe' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'p g_probe' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue'

assert_fixed debugger_read_not_counted '$1 = 0'
assert_fixed debugger_read_not_counted '$2 = 0'
assert_count debugger_read_not_counted '^2[[:space:]]+read watchpoint[[:space:]]+keep[[:space:]]+y' 1
assert_count debugger_read_not_counted 'breakpoint already hit 1 time' 1
assert_fixed debugger_read_not_counted 'Value = 11'
assert_fixed debugger_read_not_counted '$3 = 11'
assert_fixed debugger_read_not_counted 'Value = 22'
assert_fixed debugger_read_not_counted 'RW_FINAL=33 SINK=66'
assert_contains debugger_read_not_counted "$EXITED"

# 5. 阴性对照：关闭硬件观察点后 rwatch/awatch 均被拒绝，软件单步无法观察读
run_gdb "$BIN" hardware_required 0 \
    -ex 'set can-use-hw-watchpoints 0' \
    -ex 'break rw_sequence' \
    -ex 'run rw' \
    -ex 'rwatch g_probe' \
    -ex 'awatch g_probe' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_count hardware_required "Can't set read/access watchpoint when hardware watchpoints are disabled\." 2
assert_count hardware_required '^1[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 1
assert_absent hardware_required 'read watchpoint'
assert_absent hardware_required 'acc watchpoint'
assert_fixed hardware_required 'RW_FINAL=33 SINK=66'
assert_contains hardware_required "$EXITED"

# 6. watch 与 rwatch 叠加在同一地址：两种停止消息交替出现，共占两个硬件槽位
run_gdb "$BIN" watch_plus_rwatch 0 \
    -ex 'break rw_sequence' \
    -ex 'run rw' \
    -ex 'watch g_probe' \
    -ex 'rwatch g_probe' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue'

assert_fixed watch_plus_rwatch 'Hardware watchpoint 2: g_probe'
assert_fixed watch_plus_rwatch 'Hardware read watchpoint 3: g_probe'
assert_count watch_plus_rwatch '^2[[:space:]]+hw watchpoint[[:space:]]+keep[[:space:]]+y' 1
assert_count watch_plus_rwatch '^3[[:space:]]+read watchpoint[[:space:]]+keep[[:space:]]+y' 1
assert_count watch_plus_rwatch '^Old value = ' 3
assert_count watch_plus_rwatch '^Value = ' 4
assert_fixed watch_plus_rwatch 'RW_FINAL=33 SINK=66'
assert_contains watch_plus_rwatch "$EXITED"

# 7. awatch 槽位记账：一个 awatch + 四个 watch 超过 4 槽，删掉一个后其余命中
run_gdb "$BIN" awatch_slot_accounting 0 \
    -ex 'break write_all_slots' \
    -ex 'run wide' \
    -ex 'awatch g_probe' \
    -ex 'watch g_slot0' \
    -ex 'watch g_slot1' \
    -ex 'watch g_slot2' \
    -ex 'watch g_slot3' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'delete 6' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue'

assert_count awatch_slot_accounting '^([2-6])[[:space:]]+(acc|hw) watchpoint[[:space:]]+keep[[:space:]]+y' 5
assert_fixed awatch_slot_accounting 'Warning:'
assert_fixed awatch_slot_accounting 'Could not insert hardware watchpoint 6.'
assert_fixed awatch_slot_accounting 'You may have requested too many hardware breakpoints/watchpoints.'
assert_fixed awatch_slot_accounting 'Command aborted.'
assert_fixed awatch_slot_accounting 'Hardware watchpoint 3: g_slot0'
assert_fixed awatch_slot_accounting 'Hardware watchpoint 4: g_slot1'
assert_fixed awatch_slot_accounting 'Hardware watchpoint 5: g_slot2'
assert_fixed awatch_slot_accounting 'WIDE_FINAL=1,2,3,4,5'
assert_contains awatch_slot_accounting "$EXITED"

# 8. 五个 rwatch 同样受 4 槽限制：设置回显成功，continue 才报插入失败
run_gdb "$BIN" rwatch_slot_limit 1 \
    -ex 'break write_all_slots' \
    -ex 'run wide' \
    -ex 'rwatch g_slot0' \
    -ex 'rwatch g_slot1' \
    -ex 'rwatch g_slot2' \
    -ex 'rwatch g_slot3' \
    -ex 'rwatch g_slot4' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_count rwatch_slot_limit 'Hardware read watchpoint [2-6]: g_slot' 5
assert_count rwatch_slot_limit '^([2-6])[[:space:]]+read watchpoint[[:space:]]+keep[[:space:]]+y' 5
assert_fixed rwatch_slot_limit 'Warning:'
assert_fixed rwatch_slot_limit 'Could not insert hardware watchpoint 6.'
assert_fixed rwatch_slot_limit 'You may have requested too many hardware breakpoints/watchpoints.'
assert_fixed rwatch_slot_limit 'Command aborted.'
assert_absent rwatch_slot_limit 'WIDE_FINAL='
assert_absent rwatch_slot_limit 'exited normally'

# 9. 非法 rwatch/awatch 表达式与越界局部变量：当场报错、不建表项
run_gdb "$BIN" bad_rwatch_arguments 0 \
    -ex 'break main' \
    -ex 'run rw' \
    -ex 'rwatch no_such_global' \
    -ex 'awatch local' \
    -ex 'rwatch' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_fixed bad_rwatch_arguments 'No symbol "no_such_global" in current context.'
assert_fixed bad_rwatch_arguments 'No symbol "local" in current context.'
assert_fixed bad_rwatch_arguments 'Argument required (expression to compute).'
assert_count bad_rwatch_arguments '^1[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 1
assert_absent bad_rwatch_arguments 'read watchpoint'
assert_absent bad_rwatch_arguments 'acc watchpoint'
assert_fixed bad_rwatch_arguments 'RW_FINAL=33 SINK=66'
assert_contains bad_rwatch_arguments "$EXITED"

date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf '\nALL_RWATCH_AWATCH_ASSERTIONS checks=%d failures=%d\n' "$CHECKS" "$FAILURES"
exit "$FAILURES"
