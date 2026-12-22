#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/temporary-breakpoint"
SCEN="$CTX/scenarios"
BIN="$CTX/temporary_breakpoint"
SRC="src/temporary_breakpoint.c"
CFLAGS=(-g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer)
export CC="${CC:-gcc}"
export DEBUGINFOD_URLS=

printf '$ bash scripts/run-temporary-breakpoint.sh\n'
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
    printf 'COMPILE_DID_NOT_PRODUCE_EXECUTABLE=%s\n' "$BIN" >&2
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

run_gdb() {
    local name="$1"
    shift
    local out="$SCEN/$name.out"
    local -a gdb_cmd=(gdb)
    if command -v stdbuf >/dev/null 2>&1; then
        gdb_cmd=(stdbuf -o0 -e0 gdb)
    fi
    printf '\n===== SCENARIO %s =====\n' "$name"
    printf '$ gdb -q -nx -batch %s' "$BIN"
    printf ' %q' "$@"
    printf '\n'
    "${gdb_cmd[@]}" -q -nx -batch "$BIN" "${COMMON[@]}" "$@" 2>&1 | tee "$out"
    local rc=${PIPESTATUS[0]}
    printf '[gdb_exit=%d]\n' "$rc"
    printf '%s\n' "$rc" > "$SCEN/$name.rc"
    if [[ "$rc" -eq 0 ]]; then
        pass "$name gdb_exit=0"
    else
        fail "$name gdb_exit expected=0 actual=$rc"
    fi
}

run_help() {
    local name="$1"
    shift
    local out="$SCEN/$name.out"
    printf '\n===== SCENARIO %s =====\n' "$name"
    printf '$ gdb -q -nx -batch'
    printf ' %q' "$@"
    printf '\n'
    gdb -q -nx -batch "$@" 2>&1 | tee "$out"
    local rc=${PIPESTATUS[0]}
    printf '[gdb_exit=%d]\n' "$rc"
    printf '%s\n' "$rc" > "$SCEN/$name.rc"
    if [[ "$rc" -eq 0 ]]; then
        pass "$name gdb_exit=0"
    else
        fail "$name gdb_exit expected=0 actual=$rc"
    fi
}

VISIT_LINE=$(grep -n -F 'int numerator = 100 + step;' "$SRC" | head -n 1 | cut -d: -f1)
FAULT_LINE=$(grep -n -F 'int quotient = numerator / denominator;' "$SRC" | head -n 1 | cut -d: -f1)
DONE_LINE=$(grep -n -F 'printf("TB_DONE steps=%d\n", STEPS);' "$SRC" | head -n 1 | cut -d: -f1)
if [[ "$VISIT_LINE" =~ ^[0-9]+$ ]] && [[ "$FAULT_LINE" =~ ^[0-9]+$ ]] && [[ "$DONE_LINE" =~ ^[0-9]+$ ]]; then
    pass "source lines visit=$VISIT_LINE fault=$FAULT_LINE done=$DONE_LINE"
else
    fail "cannot locate visit/fault/done source lines"
    exit 1
fi
VISIT_LOC="$SRC:$VISIT_LINE"
FAULT_LOC="$SRC:$FAULT_LINE"
DONE_LOC="$SRC:$DONE_LINE"
EXITED='\[Inferior 1 \(process [0-9]+\) exited normally\]'
SIGFPE='Program received signal SIGFPE, Arithmetic exception.'
DONE='TB_DONE steps=6'
EMPTY_BP='No breakpoints, watchpoints, tracepoints, or catchpoints.'

printf 'VISIT_LOC=%s\nFAULT_LOC=%s\nDONE_LOC=%s\n' "$VISIT_LOC" "$FAULT_LOC" "$DONE_LOC"
printf '\n--- %s ---\n' "$SRC"
nl -ba "$SRC"

COMMON=(-ex 'set pagination off' -ex 'set debuginfod enabled off' \
        -ex 'set confirm off' -ex 'set breakpoint pending off' \
        -ex 'set trace-commands on')

# 1. 核心阳性：tbreak 命中后自动删除，继续运行不再停
run_gdb tbreak_hit_delete \
    -ex "tbreak $VISIT_LOC" \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'info breakpoints' \
    -ex 'p step' \
    -ex 'continue' \
    -ex 'info breakpoints'

assert_contains tbreak_hit_delete 'Temporary breakpoint 1 at 0x[0-9a-f]+: file src/temporary_breakpoint.c, line [0-9]+'
assert_fixed tbreak_hit_delete '1       breakpoint     del  y'
assert_contains tbreak_hit_delete 'Temporary breakpoint 1, visit \(step=0, fault_enabled=0\) at src/temporary_breakpoint.c:[0-9]+'
assert_fixed tbreak_hit_delete "$EMPTY_BP"
assert_fixed tbreak_hit_delete '$1 = 0'
assert_count tbreak_hit_delete '^VISIT step=' 6
assert_count tbreak_hit_delete '^RESULT step=' 6
assert_fixed tbreak_hit_delete "$DONE"
assert_contains tbreak_hit_delete "$EXITED"
assert_absent tbreak_hit_delete 'Breakpoint 1, visit'

# 2. 阴性对照：同一位置用普通 break，六轮经过停六次
run_gdb plain_break_control \
    -ex "break $VISIT_LOC" \
    -ex 'run' \
    -ex 'continue' -ex 'continue' -ex 'continue' \
    -ex 'continue' -ex 'continue' \
    -ex 'info breakpoints' \
    -ex 'delete breakpoints' \
    -ex 'continue'

assert_count plain_break_control 'Breakpoint 1, visit \(step=[0-9], fault_enabled=0\)' 6
assert_fixed plain_break_control '1       breakpoint     keep y'
assert_fixed plain_break_control 'breakpoint already hit 6 times'
assert_count plain_break_control '^VISIT step=' 6
assert_fixed plain_break_control "$DONE"
assert_contains plain_break_control "$EXITED"

# 3. once 语义之一：break + enable once 1，命中后禁用而非删除
run_gdb enable_once_equivalent \
    -ex "break $VISIT_LOC" \
    -ex 'enable once 1' \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'info breakpoints' \
    -ex 'p step' \
    -ex 'continue' \
    -ex 'info breakpoints'

assert_fixed enable_once_equivalent '1       breakpoint     dis  y'
assert_contains enable_once_equivalent 'Breakpoint 1, visit \(step=0, fault_enabled=0\) at src/temporary_breakpoint.c:[0-9]+'
assert_fixed enable_once_equivalent '1       breakpoint     dis  n'
assert_fixed enable_once_equivalent 'breakpoint already hit 1 time'
assert_fixed enable_once_equivalent '$1 = 0'
assert_count enable_once_equivalent '^VISIT step=' 6
assert_fixed enable_once_equivalent "$DONE"
assert_contains enable_once_equivalent "$EXITED"
assert_absent enable_once_equivalent 'Breakpoint 1, visit \(step=1'

# 4. once 语义之二：break + enable delete 1 与 tbreak 完全等价
run_gdb enable_delete_equivalent \
    -ex "break $VISIT_LOC" \
    -ex 'enable delete 1' \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_fixed enable_delete_equivalent '1       breakpoint     del  y'
assert_contains enable_delete_equivalent 'Temporary breakpoint 1, visit \(step=0, fault_enabled=0\) at src/temporary_breakpoint.c:[0-9]+'
assert_fixed enable_delete_equivalent "$EMPTY_BP"
assert_count enable_delete_equivalent '^VISIT step=' 6
assert_fixed enable_delete_equivalent "$DONE"
assert_contains enable_delete_equivalent "$EXITED"

# 5. 一次性故障捕获：条件 tbreak 在首次除零前停下，继续后触发 SIGFPE
run_gdb fault_capture_tbreak \
    -ex "tbreak $FAULT_LOC if step == 3" \
    -ex 'info breakpoints' \
    -ex 'run --fault' \
    -ex 'info breakpoints' \
    -ex 'p step' \
    -ex 'p numerator' \
    -ex 'p denominator' \
    -ex 'continue' \
    -ex 'p step' \
    -ex 'p denominator' \
    -ex 'continue'

assert_fixed fault_capture_tbreak '1       breakpoint     del  y'
assert_fixed fault_capture_tbreak 'stop only if step == 3'
assert_contains fault_capture_tbreak 'Temporary breakpoint 1, divide_at \(step=3, numerator=103, fault_enabled=1\) at src/temporary_breakpoint.c:[0-9]+'
assert_fixed fault_capture_tbreak "$EMPTY_BP"
assert_fixed fault_capture_tbreak '$1 = 3'
assert_fixed fault_capture_tbreak '$2 = 103'
assert_fixed fault_capture_tbreak '$3 = 0'
assert_fixed fault_capture_tbreak "$SIGFPE"
assert_fixed fault_capture_tbreak 'divide_at (step=3, numerator=103, fault_enabled=1)'
assert_count fault_capture_tbreak '^VISIT step=' 4
assert_absent fault_capture_tbreak '^RESULT step=3'
assert_absent fault_capture_tbreak "$DONE"

# 6. 故障基线：不加断点直接触发 SIGFPE
run_gdb fault_baseline \
    -ex 'run --fault' \
    -ex 'p step' \
    -ex 'p denominator'

assert_fixed fault_baseline "$SIGFPE"
assert_fixed fault_baseline '$1 = 3'
assert_fixed fault_baseline '$2 = 0'
assert_count fault_baseline '^VISIT step=' 4
assert_absent fault_baseline "$DONE"

# 7. 阴性对照：命中后再次设置同一条件 tbreak，第二轮经过不再停
run_gdb negative_after_hit \
    -ex "tbreak $VISIT_LOC if step == 2" \
    -ex 'run' \
    -ex 'info breakpoints' \
    -ex 'p step' \
    -ex "tbreak $VISIT_LOC if step == 2" \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info breakpoints'

assert_contains negative_after_hit 'Temporary breakpoint 1, visit \(step=2, fault_enabled=0\) at src/temporary_breakpoint.c:[0-9]+'
assert_fixed negative_after_hit "$EMPTY_BP"
assert_fixed negative_after_hit '$1 = 2'
assert_fixed negative_after_hit '2       breakpoint     del  y'
assert_fixed negative_after_hit 'stop only if step == 2'
assert_count negative_after_hit '^VISIT step=' 6
assert_fixed negative_after_hit "$DONE"
assert_contains negative_after_hit "$EXITED"
assert_fixed negative_after_hit "$EMPTY_BP"

# 8. 错误用法与边界：不存在的行/函数、未加载共享库符号、指向崩溃前不可达行
run_gdb wrong_location \
    -ex 'tbreak src/temporary_breakpoint.c:9999' \
    -ex 'tbreak no_such_function' \
    -ex 'tbreak pthread_create' \
    -ex 'info breakpoints' \
    -ex "tbreak $DONE_LOC" \
    -ex 'info breakpoints' \
    -ex 'run --fault' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info breakpoints'

assert_fixed wrong_location 'No line 9999 in file "src/temporary_breakpoint.c".'
assert_fixed wrong_location 'Function "no_such_function" not defined.'
assert_fixed wrong_location 'Function "pthread_create" not defined.'
assert_count wrong_location "$EMPTY_BP" 1
assert_fixed wrong_location '1       breakpoint     del  y'
assert_fixed wrong_location "$SIGFPE"
assert_fixed wrong_location '1       breakpoint     del  y'
assert_fixed wrong_location 'Program terminated with signal SIGFPE, Arithmetic exception.'
assert_count wrong_location "$EMPTY_BP" 1
assert_count wrong_location '^VISIT step=' 4
assert_absent wrong_location "$DONE"

# 9. 错误位置：tbreak printf 落在 printf@plt，进程刚启动就停在 libc 里
run_gdb early_plt_tbreak \
    -ex 'tbreak printf' \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'bt 3' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_contains early_plt_tbreak 'Temporary breakpoint 1 at 0x[0-9a-f]+$'
assert_fixed early_plt_tbreak '0x0000000000001070 <printf@plt>'
assert_fixed early_plt_tbreak '1       breakpoint     del  y'
assert_fixed early_plt_tbreak "$EMPTY_BP"
assert_contains early_plt_tbreak 'in printf \(\) from /lib/x86_64-linux-gnu/libc\.so\.6'
assert_count early_plt_tbreak '^VISIT step=' 6
assert_fixed early_plt_tbreak "$DONE"
assert_contains early_plt_tbreak "$EXITED"

# 10. 边界组合：tbreak 配合 ignore count，第三次经过才触发并自删
run_gdb tbreak_ignore \
    -ex "tbreak $VISIT_LOC" \
    -ex 'ignore 1 2' \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'info breakpoints' \
    -ex 'p step' \
    -ex 'continue'

assert_contains tbreak_ignore 'Temporary breakpoint 1 at 0x[0-9a-f]+: file src/temporary_breakpoint.c, line [0-9]+'
assert_fixed tbreak_ignore 'ignore next 2 hits'
assert_contains tbreak_ignore 'Temporary breakpoint 1, visit \(step=2, fault_enabled=0\) at src/temporary_breakpoint.c:[0-9]+'
assert_fixed tbreak_ignore "$EMPTY_BP"
assert_fixed tbreak_ignore '$1 = 2'
assert_count tbreak_ignore '^VISIT step=' 6
assert_fixed tbreak_ignore "$DONE"
assert_contains tbreak_ignore "$EXITED"

# 11. 常见误区：GDB 15.1 不接受 break <位置> once 这种写法
run_gdb invalid_once_syntax \
    -ex "break $VISIT_LOC once" \
    -ex 'info breakpoints' \
    -ex 'run'

assert_fixed invalid_once_syntax 'malformed linespec error: unexpected string, "once"'
assert_fixed invalid_once_syntax "$EMPTY_BP"
assert_count invalid_once_syntax '^VISIT step=' 6
assert_fixed invalid_once_syntax "$DONE"
assert_contains invalid_once_syntax "$EXITED"

# 12. enable once 命中后再 enable 1：Disp 仍是 dis，重新启用后再停一次并再次禁用
run_gdb enable_once_reenable \
    -ex "break $VISIT_LOC" \
    -ex 'enable once 1' \
    -ex 'run' \
    -ex 'info breakpoints' \
    -ex 'enable 1' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_contains enable_once_reenable 'Breakpoint 1, visit \(step=0, fault_enabled=0\) at src/temporary_breakpoint.c:[0-9]+'
assert_fixed enable_once_reenable '1       breakpoint     dis  n'
assert_fixed enable_once_reenable 'breakpoint already hit 1 time'
assert_fixed enable_once_reenable '1       breakpoint     dis  y'
assert_contains enable_once_reenable 'Breakpoint 1, visit \(step=1, fault_enabled=0\) at src/temporary_breakpoint.c:[0-9]+'
assert_fixed enable_once_reenable 'breakpoint already hit 2 times'
assert_count enable_once_reenable '^VISIT step=' 6
assert_fixed enable_once_reenable "$DONE"
assert_contains enable_once_reenable "$EXITED"
assert_absent enable_once_reenable 'Breakpoint 1, visit \(step=2'

# 13. 帮助原文：tbreak 与 enable once / enable delete 的语义说明
run_help help_tbreak -ex 'help tbreak'

assert_fixed help_tbreak 'Set a temporary breakpoint.'
assert_fixed help_tbreak 'so it will be deleted when hit.  Equivalent to "break" followed'
assert_fixed help_tbreak 'by using "enable delete" on the breakpoint number.'

date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf '\nALL_TEMPORARY_BREAKPOINT_ASSERTIONS checks=%d failures=%d\n' "$CHECKS" "$FAILURES"
exit "$FAILURES"
