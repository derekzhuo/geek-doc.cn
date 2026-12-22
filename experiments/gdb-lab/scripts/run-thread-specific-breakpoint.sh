#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/thread-specific-breakpoint"
SCEN="$CTX/scenarios"
BIN="$CTX/thread_specific_breakpoint"
SRC="src/thread_specific_breakpoint.c"
CFLAGS=(-g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer -pthread)
export CC="${CC:-gcc}"
export DEBUGINFOD_URLS=

printf '$ bash scripts/run-thread-specific-breakpoint.sh\n'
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

ATTACH_LINE=$(grep -n -F 'int attached = 1;' "$SRC" | head -n 1 | cut -d: -f1)
OBSERVE_LINE=$(grep -n -F 'OBSERVE seq=' "$SRC" | head -n 1 | cut -d: -f1)
if [[ "$ATTACH_LINE" =~ ^[0-9]+$ ]] && [[ "$OBSERVE_LINE" =~ ^[0-9]+$ ]]; then
    pass "source lines attach=$ATTACH_LINE observe=$OBSERVE_LINE"
else
    fail "cannot locate attach/observe source lines"
    exit 1
fi
ATTACH_LOC="$SRC:$ATTACH_LINE"
OBSERVE_LOC="$SRC:$OBSERVE_LINE"
EXITED='\[Inferior 1 \(process [0-9]+\) exited normally\]'
DONE='TSB_DONE workers=3 rounds=2 total=6'

printf 'ATTACH_LOC=%s\nOBSERVE_LOC=%s\n' "$ATTACH_LOC" "$OBSERVE_LOC"
printf '\n--- %s ---\n' "$SRC"
nl -ba "$SRC"

COMMON=(-ex 'set pagination off' -ex 'set debuginfod enabled off' \
        -ex 'set confirm off' -ex 'set breakpoint pending off' \
        -ex 'set trace-commands on')
SETUP_THREADS=(-ex "break $ATTACH_LOC" -ex 'run' -ex 'delete 1')

# 1. info threads：四个线程全部存在时的编号、目标 ID 与停止模式
run_gdb info_threads \
    "${SETUP_THREADS[@]}" \
    -ex 'show scheduler-locking' \
    -ex 'info threads' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_fixed info_threads 'show scheduler-locking'
assert_fixed info_threads 'Mode for locking scheduler during execution is "replay".'
assert_contains info_threads 'Id   Target Id'
assert_count info_threads '^(\* 1|  2|  3|  4)    Thread 0x' 4
assert_contains info_threads '\* 1    Thread 0x[0-9a-f]+ \(LWP [0-9]+\) "thread_specific" main \('
assert_contains info_threads '  2    Thread 0x[0-9a-f]+ \(LWP [0-9]+\)'
assert_contains info_threads '  3    Thread 0x[0-9a-f]+ \(LWP [0-9]+\)'
assert_contains info_threads '  4    Thread 0x[0-9a-f]+ \(LWP [0-9]+\)'
assert_contains info_threads 'pthread_barrier_wait'
assert_fixed info_threads 'ALL_THREADS_READY attached=1'
assert_fixed info_threads "$DONE"
assert_contains info_threads "$EXITED"
LWID_2=$(grep -E '^  2    Thread 0x' "$SCEN/info_threads.out" | sed -E 's/.*\(LWP ([0-9]+)\).*/\1/' | head -n 1)
if [[ "$LWID_2" =~ ^[0-9]+$ ]]; then
    pass "extracted kernel LWID for GDB thread 2=$LWID_2"
else
    fail "cannot extract kernel LWID for GDB thread 2"
fi

# 2. 阴性对照：线程尚未创建时设置 thread 专属断点
run_gdb before_threads \
    -ex "break $OBSERVE_LOC thread 3" \
    -ex 'info breakpoints' \
    "${SETUP_THREADS[@]}" \
    -ex 'info threads' \
    -ex 'continue'

assert_fixed before_threads 'Unknown thread 3.'
assert_fixed before_threads 'No breakpoints, watchpoints, tracepoints, or catchpoints.'
assert_count before_threads '^(\* 1|  2|  3|  4)    Thread 0x' 4
assert_fixed before_threads "$DONE"
assert_contains before_threads "$EXITED"

# 3. 核心阳性：break <loc> thread 3 只让 GDB 3 号线程停止
run_gdb thread_specific \
    "${SETUP_THREADS[@]}" \
    -ex "break $OBSERVE_LOC thread 3" \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info threads' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info breakpoints' \
    -ex 'delete breakpoints' \
    -ex 'continue'

assert_fixed thread_specific 'stop only in thread 3'
assert_count thread_specific 'Thread 3 "thread_specific" hit Breakpoint 2, observe \(seq=[01], idx=1, round=[01]\)' 2
assert_fixed thread_specific 'Thread 3 "thread_specific" hit Breakpoint 2, observe (seq=0, idx=1, round=0)'
assert_fixed thread_specific 'Thread 3 "thread_specific" hit Breakpoint 2, observe (seq=1, idx=1, round=1)'
assert_absent thread_specific 'Thread 2 "thread_specific" hit'
assert_absent thread_specific 'Thread 4 "thread_specific" hit'
assert_count thread_specific 'breakpoint already hit 1 time' 1
assert_count thread_specific 'breakpoint already hit 2 times' 1
assert_count thread_specific '^OBSERVE seq=' 6
assert_fixed thread_specific "$DONE"
assert_contains thread_specific "$EXITED"

# 4. 阴性对照：不指定 thread 时，所有工作线程经过都会停
run_gdb plain_break \
    "${SETUP_THREADS[@]}" \
    -ex "break $OBSERVE_LOC" \
    -ex 'info breakpoints' \
    -ex 'continue' -ex 'continue' -ex 'continue' \
    -ex 'continue' -ex 'continue' -ex 'continue' \
    -ex 'info breakpoints' \
    -ex 'delete breakpoints' \
    -ex 'continue'

assert_absent plain_break 'stop only in thread'
assert_count plain_break 'Thread 2 "thread_specific" hit Breakpoint 2, observe' 2
assert_count plain_break 'Thread 3 "thread_specific" hit Breakpoint 2, observe' 2
assert_count plain_break 'Thread 4 "thread_specific" hit Breakpoint 2, observe' 2
assert_fixed plain_break 'breakpoint already hit 6 times'
assert_fixed plain_break "$DONE"
assert_contains plain_break "$EXITED"

# 5. 常见误区：thread apply all break <loc> 只重复设置同地址普通断点
run_gdb apply_all_break \
    "${SETUP_THREADS[@]}" \
    -ex "thread apply all break $OBSERVE_LOC" \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info breakpoints' \
    -ex 'delete breakpoints' \
    -ex 'continue'

assert_count apply_all_break '^Breakpoint [2-5] at ' 4
assert_absent apply_all_break 'stop only in thread'
assert_count apply_all_break 'breakpoint already hit' 4
assert_fixed apply_all_break "$DONE"
assert_contains apply_all_break "$EXITED"

# 6. 正确组合：thread apply all break <loc> thread $_thread 为每个线程建立专属断点
run_gdb apply_all_thread_var \
    "${SETUP_THREADS[@]}" \
    -ex "thread apply all break $OBSERVE_LOC thread \$_thread" \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info threads' \
    -ex 'info breakpoints' \
    -ex 'thread apply 2 4 continue' \
    -ex 'info breakpoints' \
    -ex 'delete breakpoints' \
    -ex 'continue'

UNIQUE_THREAD_SCOPES=$( { grep -Eo 'stop only in thread [1-4]' "$SCEN/apply_all_thread_var.out" || true; } | sort -u | wc -l | tr -d ' ')
if [[ "$UNIQUE_THREAD_SCOPES" -eq 4 ]]; then
    pass "apply_all_thread_var unique_thread_scopes=4"
else
    fail "apply_all_thread_var unique_thread_scopes expected=4 actual=$UNIQUE_THREAD_SCOPES"
fi
assert_fixed apply_all_thread_var 'stop only in thread 1'
assert_fixed apply_all_thread_var 'stop only in thread 2'
assert_fixed apply_all_thread_var 'stop only in thread 3'
assert_fixed apply_all_thread_var 'stop only in thread 4'
assert_count apply_all_thread_var '^(\* 2|  2)    Thread 0x[0-9a-f]+ \(LWP [0-9]+\) "thread_specific" observe' 1
assert_count apply_all_thread_var '^(\* 3|  3)    Thread 0x[0-9a-f]+ \(LWP [0-9]+\) "thread_specific" observe' 1
assert_count apply_all_thread_var '^(\* 4|  4)    Thread 0x[0-9a-f]+ \(LWP [0-9]+\) "thread_specific" observe' 1
assert_fixed apply_all_thread_var 'Thread 2 (Thread 0x'
assert_fixed apply_all_thread_var 'Thread 4 (Thread 0x'
assert_fixed apply_all_thread_var "$DONE"
assert_contains apply_all_thread_var "$EXITED"

# 7. 阴性对照：越界线程号、内核 LWID 误当 GDB 线程号、thread apply 无效 ID
run_gdb invalid_thread_ids \
    "${SETUP_THREADS[@]}" \
    -ex "break $OBSERVE_LOC thread 999" \
    -ex "break $OBSERVE_LOC thread $LWID_2" \
    -ex 'thread apply 999 continue' \
    -ex 'thread 999' \
    -ex 'info breakpoints' \
    -ex 'delete breakpoints' \
    -ex 'continue'

assert_count invalid_thread_ids 'Unknown thread 999\.' 2
assert_fixed invalid_thread_ids 'warning: Unknown thread 999'
assert_contains invalid_thread_ids "Unknown thread $LWID_2\\."
assert_fixed invalid_thread_ids 'No breakpoints, watchpoints, tracepoints, or catchpoints.'
assert_fixed invalid_thread_ids "$DONE"
assert_contains invalid_thread_ids "$EXITED"

# 8. 阴性对照：专属绑定到主线程 1，主线程不经过观察点，程序正常结束
run_gdb main_thread_never_hits \
    "${SETUP_THREADS[@]}" \
    -ex "break $OBSERVE_LOC thread 1" \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info breakpoints'

assert_fixed main_thread_never_hits 'stop only in thread 1'
assert_absent main_thread_never_hits '"thread_specific" hit Breakpoint 2'
assert_absent main_thread_never_hits 'breakpoint already hit'
assert_contains main_thread_never_hits 'Thread-specific breakpoint 2 deleted - thread 1 no longer in the thread list.'
assert_fixed main_thread_never_hits 'No breakpoints, watchpoints, tracepoints, or catchpoints.'
assert_count main_thread_never_hits '^OBSERVE seq=' 6
assert_fixed main_thread_never_hits "$DONE"
assert_contains main_thread_never_hits "$EXITED"

date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf '\nALL_THREAD_SPECIFIC_BREAKPOINT_ASSERTIONS checks=%d failures=%d\n' "$CHECKS" "$FAILURES"
exit "$FAILURES"
