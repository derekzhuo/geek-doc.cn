#!/usr/bin/env bash
# GDB-030: 观察点作用域、地址生命周期与局部变量失效实测脚本
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/watchpoint-scope"
SCEN="$CTX/scenarios"
BIN="$CTX/watchpoint_scope"
SRC="src/watchpoint_scope.c"
CFLAGS=(-g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer)
export CC="${CC:-gcc}"
export DEBUGINFOD_URLS=

printf '$ bash scripts/run-gdb030-watchpoint-scope.sh\n'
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
DELETED='deleted because the program has left the block'

# 1. 表达式观察点 watch local：块内命中三次，离开块被 GDB 自动删除
run_gdb "$BIN" local_expr_deleted 0 \
    -ex 'break inner_scope' \
    -ex 'run scope' \
    -ex 'p &local' \
    -ex 'watch local' \
    -ex 'info watchpoints' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'info watchpoints' \
    -ex 'continue' \
    -ex 'info watchpoints' \
    -ex 'p local' \
    -ex 'continue'

assert_fixed local_expr_deleted 'Hardware watchpoint 2: local'
assert_count local_expr_deleted 'Hardware watchpoint 2: local' 4
assert_count local_expr_deleted '^2[[:space:]]+hw watchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+local$' 3
assert_fixed local_expr_deleted 'Old value = 0'
assert_fixed local_expr_deleted 'New value = 100'
assert_fixed local_expr_deleted 'Old value = 100'
assert_fixed local_expr_deleted 'New value = 101'
assert_fixed local_expr_deleted 'Old value = 101'
assert_fixed local_expr_deleted 'New value = 102'
assert_fixed local_expr_deleted 'breakpoint already hit 3 times'
assert_contains local_expr_deleted 'Watchpoint 2 deleted because the program has left the block in'
assert_fixed local_expr_deleted 'which its expression is valid.'
assert_fixed local_expr_deleted 'No watchpoints.'
assert_fixed local_expr_deleted 'No symbol "local" in current context.'
assert_absent local_expr_deleted 'Watchpoint 2 deleted.*reuse_stack|reuse_stack.*Old value'
assert_fixed local_expr_deleted 'SCOPE_DONE sink=305 g_target=30'
assert_contains local_expr_deleted "$EXITED"

# 2. -location 观察点 watch -l local：块内三次命中后不删除，栈槽复用后在 reuse_stack 误触发
run_gdb "$BIN" local_location_persists 0 \
    -ex 'break inner_scope' \
    -ex 'break final_mark' \
    -ex 'run scope' \
    -ex 'p &local' \
    -ex 'watch -l local' \
    -ex 'info watchpoints' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'info watchpoints' \
    -ex 'continue' \
    -ex 'p &other' \
    -ex 'p local' \
    -ex 'bt' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'info watchpoints' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'info watchpoints' \
    -ex 'p g_target' \
    -ex 'delete 3' \
    -ex 'info watchpoints' \
    -ex 'continue'

assert_fixed local_location_persists 'Hardware watchpoint 3: -location local'
assert_count local_location_persists 'Hardware watchpoint 3: -location local' 8
assert_count local_location_persists '^3[[:space:]]+hw watchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+-location local$' 4
assert_fixed local_location_persists '$1 = (volatile int *) 0x7fffffffeacc'
assert_fixed local_location_persists '$2 = (volatile int *) 0x7fffffffeacc'
assert_fixed local_location_persists 'Old value = 0'
assert_fixed local_location_persists 'New value = 100'
assert_fixed local_location_persists 'Old value = 100'
assert_fixed local_location_persists 'New value = 101'
assert_fixed local_location_persists 'Old value = 101'
assert_fixed local_location_persists 'New value = 102'
assert_fixed local_location_persists 'Old value = 102'
assert_fixed local_location_persists 'New value = 200'
assert_fixed local_location_persists 'Old value = 200'
assert_fixed local_location_persists 'New value = 201'
assert_fixed local_location_persists 'Old value = 201'
assert_fixed local_location_persists 'New value = 202'
assert_contains local_location_persists 'reuse_stack \(\) at src/watchpoint_scope\.c:32'
assert_contains local_location_persists 'reuse_stack \(\) at src/watchpoint_scope\.c:33'
assert_contains local_location_persists 'reuse_stack \(\) at src/watchpoint_scope\.c:34'
assert_fixed local_location_persists 'breakpoint already hit 3 times'
assert_fixed local_location_persists 'breakpoint already hit 6 times'
assert_fixed local_location_persists 'breakpoint already hit 7 times'
assert_fixed local_location_persists 'No symbol "local" in current context.'
assert_contains local_location_persists '^#0[[:space:]]+reuse_stack \(\) at src/watchpoint_scope\.c:32$'
assert_contains local_location_persists '^#1[[:space:]]+0x[0-9a-f]+ in main \('
assert_absent local_location_persists "$DELETED"
assert_fixed local_location_persists 'SCOPE_DONE sink=305 g_target=30'
assert_contains local_location_persists "$EXITED"

# 3. 表达式 watch *p：盯的是全局 g_target，却因为表达式引用局部 p 而在出块时被删
run_gdb "$BIN" pointer_expr_deleted 0 \
    -ex 'break pointer_scope' \
    -ex 'run scope' \
    -ex 'next' \
    -ex 'p p' \
    -ex 'p &g_target' \
    -ex 'watch *p' \
    -ex 'info watchpoints' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'info watchpoints' \
    -ex 'continue'

assert_fixed pointer_expr_deleted 'Hardware watchpoint 2: *p'
assert_count pointer_expr_deleted 'Hardware watchpoint 2: \*p' 4
assert_count pointer_expr_deleted '^2[[:space:]]+hw watchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+\*p$' 1
assert_fixed pointer_expr_deleted 'Old value = 0'
assert_fixed pointer_expr_deleted 'New value = 10'
assert_fixed pointer_expr_deleted 'Old value = 10'
assert_fixed pointer_expr_deleted 'New value = 20'
assert_fixed pointer_expr_deleted 'Old value = 20'
assert_fixed pointer_expr_deleted 'New value = 30'
assert_contains pointer_expr_deleted 'Watchpoint 2 deleted because the program has left the block in'
assert_fixed pointer_expr_deleted 'which its expression is valid.'
assert_fixed pointer_expr_deleted 'No watchpoints.'
assert_fixed pointer_expr_deleted 'SCOPE_DONE sink=305 g_target=30'
assert_contains pointer_expr_deleted "$EXITED"

# 4. -location 观察点 watch -location *p：出块后仍驻留，final_mark 处还能查到
run_gdb "$BIN" pointer_location_persists 0 \
    -ex 'break pointer_scope' \
    -ex 'break final_mark' \
    -ex 'run scope' \
    -ex 'next' \
    -ex 'watch -location *p' \
    -ex 'info watchpoints' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'info watchpoints' \
    -ex 'p g_target' \
    -ex 'continue'

assert_fixed pointer_location_persists 'Hardware watchpoint 3: -location *p'
assert_count pointer_location_persists 'Hardware watchpoint 3: -location \*p' 4
assert_count pointer_location_persists '^3[[:space:]]+hw watchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+-location \*p$' 2
assert_fixed pointer_location_persists 'Old value = 0'
assert_fixed pointer_location_persists 'New value = 10'
assert_fixed pointer_location_persists 'Old value = 10'
assert_fixed pointer_location_persists 'New value = 20'
assert_fixed pointer_location_persists 'Old value = 20'
assert_fixed pointer_location_persists 'New value = 30'
assert_fixed pointer_location_persists 'breakpoint already hit 3 times'
assert_contains pointer_location_persists 'Breakpoint 2, final_mark \(\) at src/watchpoint_scope\.c:47'
assert_fixed pointer_location_persists '$1 = 30'
assert_absent pointer_location_persists "$DELETED"
assert_fixed pointer_location_persists 'SCOPE_DONE sink=305 g_target=30'
assert_contains pointer_location_persists "$EXITED"

# 5. 陈旧 -location 观察点仍占硬件槽：3 个失效局部 + 3 个全局 = 6 请求，continue 才失败
run_gdb "$BIN" stale_location_slots 0 \
    -ex 'break slot_owner' \
    -ex 'break write_slots' \
    -ex 'run slots' \
    -ex 'watch -l hole_a' \
    -ex 'watch -l hole_b' \
    -ex 'watch -l hole_c' \
    -ex 'p &hole_a' \
    -ex 'p &hole_b' \
    -ex 'p &hole_c' \
    -ex 'info watchpoints' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'p &hole_a' \
    -ex 'info watchpoints' \
    -ex 'watch g_slot[0]' \
    -ex 'watch g_slot[1]' \
    -ex 'watch g_slot[2]' \
    -ex 'continue' \
    -ex 'delete 3 4 5' \
    -ex 'info watchpoints' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue'

assert_fixed stale_location_slots 'Hardware watchpoint 3: -location hole_a'
assert_fixed stale_location_slots 'Hardware watchpoint 4: -location hole_b'
assert_fixed stale_location_slots 'Hardware watchpoint 5: -location hole_c'
assert_fixed stale_location_slots 'New value = 1'
assert_fixed stale_location_slots 'New value = 2'
assert_fixed stale_location_slots 'New value = 3'
assert_contains stale_location_slots 'Breakpoint 2, write_slots \(\) at src/watchpoint_scope\.c:63'
assert_fixed stale_location_slots 'No symbol "hole_a" in current context.'
assert_count stale_location_slots '^3[[:space:]]+hw watchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+-location hole_a$' 2
assert_count stale_location_slots '^4[[:space:]]+hw watchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+-location hole_b$' 2
assert_count stale_location_slots '^5[[:space:]]+hw watchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+-location hole_c$' 2
assert_fixed stale_location_slots 'Warning:'
assert_fixed stale_location_slots 'Could not insert hardware watchpoint 4.'
assert_fixed stale_location_slots 'Could not insert hardware watchpoint 5.'
assert_fixed stale_location_slots 'Could not insert hardware breakpoints:'
assert_fixed stale_location_slots 'You may have requested too many hardware breakpoints/watchpoints.'
assert_fixed stale_location_slots 'Command aborted.'
assert_absent stale_location_slots 'Could not insert hardware watchpoint 6'
assert_absent stale_location_slots 'Could not insert hardware watchpoint 7'
assert_absent stale_location_slots 'Could not insert hardware watchpoint 8'
assert_fixed stale_location_slots 'Hardware watchpoint 6: g_slot[0]'
assert_fixed stale_location_slots 'Hardware watchpoint 7: g_slot[1]'
assert_fixed stale_location_slots 'Hardware watchpoint 8: g_slot[2]'
assert_fixed stale_location_slots 'SLOTS_DONE sink=6 g=1,2,3,4'
assert_contains stale_location_slots "$EXITED"

# 6. 软件观察点对照：set can-use-hw-watchpoints 0 后表达式 watch local 同样出块即删
run_gdb "$BIN" software_local_deleted 0 \
    -ex 'set can-use-hw-watchpoints 0' \
    -ex 'break inner_scope' \
    -ex 'run scope' \
    -ex 'watch local' \
    -ex 'info watchpoints' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'info watchpoints' \
    -ex 'continue'

assert_fixed software_local_deleted 'Watchpoint 2: local'
assert_count software_local_deleted '^Watchpoint 2: local$' 4
assert_count software_local_deleted '^2[[:space:]]+watchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+local$' 1
assert_absent software_local_deleted 'Hardware watchpoint'
assert_fixed software_local_deleted 'Old value = 0'
assert_fixed software_local_deleted 'New value = 100'
assert_fixed software_local_deleted 'Old value = 100'
assert_fixed software_local_deleted 'New value = 101'
assert_fixed software_local_deleted 'Old value = 101'
assert_fixed software_local_deleted 'New value = 102'
assert_contains software_local_deleted 'Watchpoint 2 deleted because the program has left the block in'
assert_fixed software_local_deleted 'No watchpoints.'
assert_fixed software_local_deleted 'SCOPE_DONE sink=305 g_target=30'
assert_contains software_local_deleted "$EXITED"

# 7. 软件 -location 观察点：同样跨出作用域，并在复用栈槽的 reuse_stack 里命中
run_gdb "$BIN" software_location_stale 0 \
    -ex 'set can-use-hw-watchpoints 0' \
    -ex 'break inner_scope' \
    -ex 'run scope' \
    -ex 'watch -l local' \
    -ex 'info watchpoints' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'info watchpoints' \
    -ex 'p &other' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'info watchpoints' \
    -ex 'delete 2' \
    -ex 'info watchpoints' \
    -ex 'continue'

assert_fixed software_location_stale 'Watchpoint 2: -location local'
assert_count software_location_stale '^2[[:space:]]+watchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+-location local$' 3
assert_absent software_location_stale 'Hardware watchpoint'
assert_fixed software_location_stale 'Old value = 102'
assert_fixed software_location_stale 'New value = 200'
assert_fixed software_location_stale 'Old value = 200'
assert_fixed software_location_stale 'New value = 201'
assert_fixed software_location_stale 'Old value = 201'
assert_fixed software_location_stale 'New value = 202'
assert_contains software_location_stale 'reuse_stack \(\) at src/watchpoint_scope\.c:32'
assert_fixed software_location_stale 'breakpoint already hit 4 times'
assert_fixed software_location_stale 'breakpoint already hit 6 times'
assert_absent software_location_stale "$DELETED"
assert_fixed software_location_stale 'No watchpoints.'
assert_fixed software_location_stale 'SCOPE_DONE sink=305 g_target=30'
assert_contains software_location_stale "$EXITED"

# 8. 阴性对照：块外再对局部符号下 watch，当场报 No symbol，不建表项
run_gdb "$BIN" out_of_scope_symbols 0 \
    -ex 'break reuse_stack' \
    -ex 'run scope' \
    -ex 'watch local' \
    -ex 'watch -l local' \
    -ex 'watch local + g_target' \
    -ex 'watch *p' \
    -ex 'info watchpoints' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_count out_of_scope_symbols 'No symbol "local" in current context\.' 3
assert_fixed out_of_scope_symbols 'No symbol "p" in current context.'
assert_fixed out_of_scope_symbols 'No watchpoints.'
assert_count out_of_scope_symbols '^1[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 1
assert_absent out_of_scope_symbols 'hw watchpoint'
assert_fixed out_of_scope_symbols 'SCOPE_DONE sink=305 g_target=30'
assert_contains out_of_scope_symbols "$EXITED"

# 9. 把上一帧抄下的地址设成 -location 观察点：跨帧命中复用同一栈槽的 other
run_gdb "$BIN" address_literal_watch 0 \
    -ex 'break inner_scope' \
    -ex 'break reuse_stack' \
    -ex 'run scope' \
    -ex 'p &local' \
    -ex 'continue' \
    -ex 'p local' \
    -ex 'p &other' \
    -ex 'watch -l *(int*)$1' \
    -ex 'info watchpoints' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'continue' \
    -ex 'info watchpoints' \
    -ex 'delete 3' \
    -ex 'info watchpoints' \
    -ex 'continue'

assert_fixed address_literal_watch 'Hardware watchpoint 3: -location *(int*)$1'
assert_count address_literal_watch 'Hardware watchpoint 3: -location \*\(int\*\)\$1' 4
assert_count address_literal_watch '^3[[:space:]]+hw watchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+-location \*\(int\*\)\$1$' 2
assert_fixed address_literal_watch 'No symbol "local" in current context.'
assert_fixed address_literal_watch 'Old value = 102'
assert_fixed address_literal_watch 'New value = 200'
assert_fixed address_literal_watch 'Old value = 200'
assert_fixed address_literal_watch 'New value = 201'
assert_fixed address_literal_watch 'Old value = 201'
assert_fixed address_literal_watch 'New value = 202'
assert_contains address_literal_watch 'reuse_stack \(\) at src/watchpoint_scope\.c:32'
assert_fixed address_literal_watch 'breakpoint already hit 3 times'
assert_absent address_literal_watch "$DELETED"
assert_fixed address_literal_watch 'No watchpoints.'
assert_fixed address_literal_watch 'SCOPE_DONE sink=305 g_target=30'
assert_contains address_literal_watch "$EXITED"

date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf '\nALL_WATCHPOINT_SCOPE_ASSERTIONS checks=%d failures=%d\n' "$CHECKS" "$FAILURES"
exit "$FAILURES"
