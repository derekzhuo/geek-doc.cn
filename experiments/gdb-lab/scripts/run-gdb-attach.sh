#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/gdb-attach"
SCEN="$CTX/scenarios"
BIN="$CTX/attach_target"
SRC="src/attach_target.c"
EXPECTED_CFLAGS="-g -O0 -Wall -Wextra -fno-omit-frame-pointer"
export CC="${CC:-gcc}"
export DEBUGINFOD_URLS=

printf '$ bash scripts/run-gdb-attach.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release
printf 'PTRACE_SCOPE=%s\n' "$(cat /proc/sys/kernel/yama/ptrace_scope 2>&1)"
printf 'SELF_CAPEFF=%s\n' "$(awk '/^CapEff:/{print $2}' /proc/self/status)"
printf 'SELF_UID=%s\n' "$(id -u)"

rm -rf "$CTX"
mkdir -p "$SCEN"
make attach-target-bin CC="$CC" CFLAGS="$EXPECTED_CFLAGS" || exit 1

OBSERVE_LINE=$(grep -n -F 'attach_marker = 0x5A16' "$SRC" | head -n 1 | cut -d: -f1)
SIGNAL_LINE=$(grep -n -F 'attach_signal_count++;' "$SRC" | head -n 1 | cut -d: -f1)
STEP_LINE=$(grep -n -F 'heartbeat_step(int index' "$SRC" | head -n 1 | cut -d: -f1)
printf 'SOURCE_LINES marker=%s signal=%s heartbeat_step=%s\n' \
  "$OBSERVE_LINE" "$SIGNAL_LINE" "$STEP_LINE"
nl -ba "$SRC"

FAILURES=0
CHECKS=0
declare -A JOBS=()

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

pid_file_abs() {
    printf '%s/%s.pid' "$SCEN" "$1"
}

inferior_file_abs() {
    printf '%s/%s.inferior.out' "$SCEN" "$1"
}

read_pid() {
    local name="$1"
    local file
    file=$(pid_file_abs "$name")
    [[ -r "$file" ]] || return 1
    local pid
    pid=$(tr -d '[:space:]' < "$file")
    [[ "$pid" =~ ^[0-9]+$ ]] || return 1
    printf '%s\n' "$pid"
}

process_state() {
    local pid="$1"
    local stat rest
    if [[ ! -r "/proc/$pid/stat" ]]; then
        printf 'GONE\n'
        return 0
    fi
    stat=$(<"/proc/$pid/stat")
    rest=${stat#*) }
    printf '%s\n' "${rest%% *}"
}

process_argv0() {
    local pid="$1"
    local argv0
    [[ -r "/proc/$pid/cmdline" ]] || return 1
    IFS= read -r -d '' argv0 < "/proc/$pid/cmdline" || true
    printf '%s\n' "$argv0"
}

process_starttime() {
    local pid="$1"
    local stat rest
    [[ -r "/proc/$pid/stat" ]] || return 1
    stat=$(<"/proc/$pid/stat")
    rest=${stat#*) }
    set -- $rest
    printf '%s\n' "$20"
}

verify_pid_identity() {
    local name="$1"
    local pid="$2"
    local allow_initialize="${3:-0}"
    local argv0 starttime expected_start
    [[ "$pid" =~ ^[0-9]+$ ]] || return 1
    [[ -r "/proc/$pid/cmdline" ]] || return 1
    argv0=$(process_argv0 "$pid")
    [[ "$argv0" == "$BIN" ]] || return 1
    starttime=$(process_starttime "$pid") || return 1
    if [[ ! -r "$SCEN/$name.start" ]]; then
        [[ "$allow_initialize" -eq 1 ]] || return 1
        printf '%s\n' "$starttime" > "$SCEN/$name.start"
    fi
    expected_start=$(<"$SCEN/$name.start")
    [[ -n "$expected_start" && "$starttime" == "$expected_start" ]] || return 1
    return 0
}

wait_pid_file() {
    local name="$1"
    local i
    for ((i = 0; i < 40; i++)); do
        if read_pid "$name" >/dev/null 2>&1; then
            return 0
        fi
        sleep 0.05
    done
    return 1
}

start_target() {
    local name="$1"
    local ticks="$2"
    local interval="$3"
    local pid
    (
        "$BIN" --pid-file "$(pid_file_abs "$name")" --ticks "$ticks" \
          --interval-ms "$interval" > "$(inferior_file_abs "$name")" 2>&1
        printf '%s\n' "$?" > "$SCEN/$name.target_rc"
    ) 2>/dev/null &
    JOBS["$name"]=$!
    if ! wait_pid_file "$name"; then
        fail "$name pid_file_missing_after_start"
        return 1
    fi
    pid=$(read_pid "$name")
    if verify_pid_identity "$name" "$pid" 1; then
        printf 'TARGET_START scenario=%s pid=%s ticks=%s interval_ms=%s\n' \
          "$name" "$pid" "$ticks" "$interval"
        pass "$name pid_identity_verified pid=$pid"
    else
        fail "$name pid_identity_mismatch pid=$pid"
        return 1
    fi
    sleep 0.3
}

wait_target_exit() {
    local name="$1"
    local timeout="${2:-80}"
    local pid state i rc
    if ! pid=$(read_pid "$name"); then
        fail "$name wait_pid_unavailable"
        return 1
    fi
    for ((i = 0; i < timeout; i++)); do
        state=$(process_state "$pid")
        if [[ "$state" == "GONE" || "$state" == "Z" ]]; then
            wait "${JOBS[$name]}"
            if [[ ! -r "$SCEN/$name.target_rc" ]]; then
                fail "$name target_rc_missing"
                return 1
            fi
            rc=$(<"$SCEN/$name.target_rc")
            printf 'TARGET_EXIT scenario=%s pid=%s rc=%s state=%s\n' "$name" "$pid" "$rc" "$state"
            return 0
        fi
        sleep 0.1
    done
    state=$(process_state "$pid")
    fail "$name process_still_running pid=$pid state=$state"
    return 1
}

cleanup() {
    local file base pid state
    for file in "$SCEN"/*.pid; do
        [[ -e "$file" ]] || continue
        base=$(basename "$file" .pid)
        pid=$(tr -d '[:space:]' < "$file")
        [[ "$pid" =~ ^[0-9]+$ ]] || continue
        state=$(process_state "$pid")
        [[ "$state" != "GONE" && "$state" != "Z" ]] || continue
        if verify_pid_identity "$base" "$pid"; then
            echo "CLEANUP_KILL scenario=$base pid=$pid"
            kill -KILL "$pid" 2>/dev/null || true
        else
            echo "CLEANUP_REFUSED scenario=$base pid=$pid identity_mismatch"
        fi
    done
}
trap cleanup EXIT

record_gdb_rc() {
    local name="$1"
    local rc="$2"
    local expected="$3"
    printf '[gdb_exit=%d]\n' "$rc"
    printf '%s\n' "$rc" > "$SCEN/$name.rc"
    if [[ "$rc" -eq "$expected" ]]; then
        pass "$name gdb_exit=$rc expected=$expected"
    else
        fail "$name gdb_exit expected=$expected actual=$rc"
    fi
}

run_gdb() {
    local name="$1"
    local expected_rc="$2"
    shift 2
    printf '\n===== SCENARIO %s =====\n' "$name"
    printf '$ gdb -q -nx -batch %s' "$BIN"
    printf ' %q' "$@"
    printf '\n'
    gdb -q -nx -batch "$BIN" "$@" 2>&1 | tee "$SCEN/$name.out"
    local rc=${PIPESTATUS[0]}
    record_gdb_rc "$name" "$rc" "$expected_rc"
}

start_gdb_bg() {
    local name="$1"
    shift
    printf '\n===== SCENARIO %s =====\n' "$name"
    printf '$ gdb -q -nx -batch %s' "$BIN"
    printf ' %q' "$@"
    printf '\n'
    gdb -q -nx -batch "$BIN" "$@" > "$SCEN/$name.out" 2>&1 &
    GDB_BG_PID=$!
}

finish_gdb_bg() {
    local name="$1"
    local expected_rc="$2"
    local rc
    wait "$GDB_BG_PID"
    rc=$?
    cat "$SCEN/$name.out"
    record_gdb_rc "$name" "$rc" "$expected_rc"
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

assert_absent() {
    local name="$1"
    local pattern="$2"
    if grep -Eq "$pattern" "$SCEN/$name.out"; then
        fail "$name unexpected_regex=$pattern"
    else
        pass "$name absent=$pattern"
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
    local count
    count=$( { tr -d '\r' < "$SCEN/$name.out" | grep -Eo "$pattern" || true; } | wc -l | tr -d ' ')
    if [[ "$count" -eq "$expected" ]]; then
        pass "$name count=$expected pattern=$pattern"
    else
        fail "$name count expected=$expected actual=$count pattern=$pattern"
    fi
}

assert_inferior_count() {
    local name="$1"
    local pattern="$2"
    local expected="$3"
    local count
    count=$( { tr -d '\r' < "$(inferior_file_abs "$name")" | grep -Eo "$pattern" || true; } | wc -l | tr -d ' ')
    if [[ "$count" -eq "$expected" ]]; then
        pass "$name inferior_count=$expected pattern=$pattern"
    else
        fail "$name inferior_count expected=$expected actual=$count pattern=$pattern"
    fi
}

assert_target_rc() {
    local name="$1"
    local expected="$2"
    local file="$SCEN/$name.target_rc"
    local rc
    if [[ ! -r "$file" ]]; then
        fail "$name target_rc_missing"
        return
    fi
    rc=$(<"$file")
    if [[ "$rc" == "$expected" ]]; then
        pass "$name target_rc=$rc"
    else
        fail "$name target_rc expected=$expected actual=$rc"
    fi
}

assert_target_running() {
    local name="$1"
    local pid state
    pid=$(read_pid "$name")
    state=$(process_state "$pid")
    if [[ "$state" != "t" && "$state" != "T" && "$state" != "GONE" && "$state" != "Z" ]]; then
        pass "$name target_not_stopped state=$state"
    else
        fail "$name target_stopped_or_gone state=$state"
    fi
}

COMMON=(-ex 'set pagination off' -ex 'set debuginfod enabled off' -ex 'set confirm on' -ex 'set trace-commands on')

run_gdb help 0 "${COMMON[@]}" -ex 'help attach' -ex 'help detach'
assert_fixed help 'Attach to a process or file outside of GDB.'
assert_fixed help 'For a process id, you must have permission to send the process a signal,'
assert_fixed help 'If a process, it is no longer traced, and it continues its execution.'

# 场景 2：attach 基本流程、暂停证据、符号与 detach 后恢复
start_target basic 45 100
basic_pid=$(read_pid basic)
printf 'OBSERVE scenario=basic phase=before state=%s ticks=%s\n' \
  "$(process_state "$basic_pid")" "$(grep -c '^TICK=' "$SCEN/basic.inferior.out" || true)"
start_gdb_bg basic "${COMMON[@]}" -p "$basic_pid" \
  -ex 'info inferiors' -ex 'bt 4' -ex 'print attach_marker' -ex 'print attach_tick_seen' \
  -ex 'shell sleep 1.2' -ex 'detach'
sleep 0.5
state_during=$(process_state "$basic_pid")
ticks_during=$(grep -c '^TICK=' "$SCEN/basic.inferior.out" || true)
printf 'ATTACH_HOLD scenario=basic state=%s ticks_so_far=%s\n' "$state_during" "$ticks_during"
if [[ "$state_during" == "t" || "$state_during" == "T" ]]; then
    pass "basic traced_stop_state=$state_during"
else
    fail "basic traced_stop_state actual=$state_during"
fi
finish_gdb_bg basic 0
wait_target_exit basic 80
assert_target_rc basic 0
assert_contains basic 'process [0-9]+ +1 \(native\) +.*/build/gdb-attach/attach_target'
assert_contains basic 'in clock_nanosleep'
assert_contains basic '#2 .*heartbeat_step \(index=[0-9]+, interval_ms=100'
assert_contains basic '#3 .*main \(argc=7'
assert_fixed basic '$1 = 23062'
assert_contains basic '\$2 = [0-9]+'
assert_contains basic '\[Inferior 1 \(process [0-9]+\) detached\]'
assert_absent basic 'will be killed'
assert_inferior_count basic '^TICK=' 45
assert_inferior_count basic '^DONE pid=[0-9]+ ticks=45 signals=0$' 1
assert_inferior_count basic '^SIGNAL=' 0
gap_line=$(awk '/^TICK=/{ split($2, a, "="); if (prev > 0 && a[2] - prev > max) { max = a[2] - prev; at = $1 } prev = a[2] } END { printf "%d %s", max, at }' "$SCEN/basic.inferior.out")
gap_ms=${gap_line%% *}
gap_at=${gap_line#* }
printf 'TICK_GAP scenario=basic max_gap_ms=%s resumed_at=%s\n' "$gap_ms" "$gap_at"
if [[ "$gap_ms" =~ ^[0-9]+$ ]] && [[ "$gap_ms" -ge 1000 ]]; then
    pass "basic heartbeat_gap_ms=$gap_ms"
else
    fail "basic heartbeat_gap_ms=$gap_ms expected>=1000"
fi
if [[ "$ticks_during" =~ ^[0-9]+$ ]] && [[ "$ticks_during" -le 8 ]]; then
    pass "basic ticks_during_hold=$ticks_during"
else
    fail "basic ticks_during_hold=$ticks_during expected<=8"
fi

# 场景 3：先加载可执行文件，再用 attach PID 子命令
start_target attach-cmd 25 100
attach_cmd_pid=$(read_pid attach-cmd)
run_gdb attach-cmd 0 "${COMMON[@]}" -ex "attach $attach_cmd_pid" \
  -ex 'info inferiors' -ex 'bt 3' -ex 'detach'
assert_contains attach-cmd "\\+attach $attach_cmd_pid"
assert_contains attach-cmd 'process [0-9]+ +1 \(native\) +.*/build/gdb-attach/attach_target'
assert_contains attach-cmd 'heartbeat_step'
assert_contains attach-cmd '\[Inferior 1 \(process [0-9]+\) detached\]'
wait_target_exit attach-cmd 60
assert_target_rc attach-cmd 0
assert_inferior_count attach-cmd '^TICK=' 25
assert_inferior_count attach-cmd '^DONE pid=[0-9]+ ticks=25 signals=0$' 1

# 场景 4：attach 后直接 quit，默认自动确认并 detach，而不是 kill
start_target quit-attached 20 100
quit_pid=$(read_pid quit-attached)
run_gdb quit-attached 0 "${COMMON[@]}" -p "$quit_pid" -ex 'info inferiors' -ex 'quit'
assert_fixed quit-attached 'A debugging session is active.'
assert_contains quit-attached 'Inferior 1 \[process [0-9]+\] will be detached\.'
assert_contains quit-attached 'Quit anyway\? \(y or n\) \[answered Y; input not from terminal\]'
assert_contains quit-attached '\[Inferior 1 \(process [0-9]+\) detached\]'
assert_absent quit-attached 'will be killed'
wait_target_exit quit-attached 60
assert_target_rc quit-attached 0
assert_inferior_count quit-attached '^TICK=' 20
assert_inferior_count quit-attached '^DONE pid=[0-9]+ ticks=20 signals=0$' 1

# 场景 5：attach 后 quit 7，退出码属于 GDB，目标仍被 detach
start_target quit-attached-exit7 18 100
quit7_pid=$(read_pid quit-attached-exit7)
run_gdb quit-attached-exit7 7 "${COMMON[@]}" -p "$quit7_pid" \
  -ex 'info inferiors' -ex 'quit 7' -ex 'printf "QUIT7_SHOULD_NOT_PRINT\n"'
assert_contains quit-attached-exit7 'will be detached\.'
assert_absent quit-attached-exit7 'QUIT7_SHOULD_NOT_PRINT'
assert_absent quit-attached-exit7 'will be killed'
wait_target_exit quit-attached-exit7 60
assert_target_rc quit-attached-exit7 0
assert_inferior_count quit-attached-exit7 '^TICK=' 18
assert_inferior_count quit-attached-exit7 '^DONE pid=[0-9]+ ticks=18 signals=0$' 1

# 场景 6：attach 后 kill，目标被终止，GDB 会话保留
start_target kill-attached 30 100
kill_pid=$(read_pid kill-attached)
run_gdb kill-attached 0 "${COMMON[@]}" -p "$kill_pid" \
  -ex 'info inferiors' -ex 'kill' -ex 'info inferiors'
assert_contains kill-attached 'Kill the program being debugged\? \(y or n\) \[answered Y; input not from terminal\]'
assert_contains kill-attached '\[Inferior 1 \(process [0-9]+\) killed\]'
assert_contains kill-attached '<null>'
assert_absent kill-attached 'exited normally'
wait_target_exit kill-attached 40
assert_target_rc kill-attached 137
if grep -q '^DONE ' "$SCEN/kill-attached.inferior.out"; then
    fail "kill-attached DONE_should_be_absent"
else
    pass "kill-attached done_absent"
fi
kill_ticks=$(grep -c '^TICK=' "$SCEN/kill-attached.inferior.out" || true)
printf 'KILL_OBSERVE scenario=kill-attached ticks_before_kill=%s state_after_wait=%s\n' \
  "$kill_ticks" "$(process_state "$kill_pid")"
if [[ "$kill_ticks" =~ ^[0-9]+$ ]] && [[ "$kill_ticks" -ge 1 && "$kill_ticks" -lt 30 ]]; then
    pass "kill-attached ticks=$kill_ticks"
else
    fail "kill-attached ticks=$kill_ticks expected=1..29"
fi

# 场景 7：不存在的 PID，-p 与 attach 子命令都报 No such process，batch 退出码仍为 0
MAX_PID=$(cat /proc/sys/kernel/pid_max)
MISSING_PID=$((MAX_PID + 1))
while [[ -e "/proc/$MISSING_PID" ]]; do
    MISSING_PID=$((MISSING_PID + 1))
done
printf 'MISSING_PID=%s pid_max=%s\n' "$MISSING_PID" "$MAX_PID"
run_gdb missing-pid 0 "${COMMON[@]}" -p "$MISSING_PID"
assert_contains missing-pid 'ptrace: No such process\.'
assert_absent missing-pid 'Detaching'
run_gdb attach-missing-pid 0 "${COMMON[@]}" -ex "attach $MISSING_PID" \
  -ex 'printf "AFTER_FAILED_ATTACH\n"' -ex 'quit'
assert_contains attach-missing-pid 'ptrace: No such process\.'
assert_fixed attach-missing-pid 'AFTER_FAILED_ATTACH'

# 场景 8：不同 uid 的 GDB 附加 root 进程被拒绝，目标保持运行并正常结束
start_target permission-uid 25 100
uid_pid=$(read_pid permission-uid)
printf '\n===== SCENARIO permission-uid =====\n'
printf '$ setpriv --reuid=65534 --regid=65534 --clear-groups gdb -q -nx -batch -p %s -ex detach\n' "$uid_pid"
( setpriv --reuid=65534 --regid=65534 --clear-groups \
    env HOME=/tmp DEBUGINFOD_URLS= \
    gdb -q -nx -batch -ex 'set debuginfod enabled off' -p "$uid_pid" -ex 'detach' 2>&1 ) \
  | tee "$SCEN/permission-uid.out"
uid_rc=${PIPESTATUS[0]}
record_gdb_rc permission-uid "$uid_rc" 1
assert_contains permission-uid 'Could not attach to process\.'
assert_contains permission-uid 'ptrace_scope'
assert_contains permission-uid 'ptrace: Inappropriate ioctl for device\.'
assert_contains permission-uid 'The program is not being run\.'
assert_absent permission-uid 'Detaching'
assert_target_running permission-uid
wait_target_exit permission-uid 60
assert_target_rc permission-uid 0
assert_inferior_count permission-uid '^TICK=' 25
assert_inferior_count permission-uid '^DONE pid=[0-9]+ ticks=25 signals=0$' 1

# 场景 9：去掉 CAP_SYS_PTRACE 的 root 在 ptrace_scope=1 下附加非后代进程被拒绝
start_target permission-cap 25 100
cap_pid=$(read_pid permission-cap)
dropped_capeff=$(setpriv --bounding-set=-sys_ptrace --inh-caps=-sys_ptrace \
  awk '/^CapEff:/{print $2}' /proc/self/status)
dropped_bit=$(( (0x$dropped_capeff & 0x80000) != 0 ))
printf '\n===== SCENARIO permission-cap =====\n'
printf 'CAP_DROP gdb_child_capeff=%s sys_ptrace_bit=%s\n' "$dropped_capeff" "$dropped_bit"
printf '$ setpriv --bounding-set=-sys_ptrace --inh-caps=-sys_ptrace gdb -q -nx -batch -p %s -ex detach\n' "$cap_pid"
( setpriv --bounding-set=-sys_ptrace --inh-caps=-sys_ptrace \
    env DEBUGINFOD_URLS= \
    gdb -q -nx -batch -ex 'set debuginfod enabled off' -p "$cap_pid" -ex 'detach' 2>&1 ) \
  | tee "$SCEN/permission-cap.out"
cap_rc=${PIPESTATUS[0]}
record_gdb_rc permission-cap "$cap_rc" 1
if [[ "$dropped_bit" -eq 0 ]]; then
    pass "permission-cap sys_ptrace_capability=dropped"
else
    fail "permission-cap sys_ptrace_capability=present"
fi
assert_contains permission-cap 'Could not attach to process\.'
assert_contains permission-cap 'ptrace_scope'
assert_contains permission-cap 'ptrace: Inappropriate ioctl for device\.'
assert_target_running permission-cap
wait_target_exit permission-cap 60
assert_target_rc permission-cap 0
assert_inferior_count permission-cap '^TICK=' 25
assert_inferior_count permission-cap '^DONE pid=[0-9]+ ticks=25 signals=0$' 1

# 场景 10：同一进程已有 tracer 时，第二个 GDB 附加失败且不影响第一个 detach
start_target second-tracer 40 100
second_pid=$(read_pid second-tracer)
start_gdb_bg second-tracer-first "${COMMON[@]}" -p "$second_pid" \
  -ex 'info inferiors' -ex 'shell sleep 1.2' -ex 'detach'
sleep 0.5
run_gdb second-tracer-second 1 "${COMMON[@]}" -p "$second_pid" -ex 'detach'
assert_contains second-tracer-second 'Could not attach to process\.'
assert_contains second-tracer-second 'warning: process [0-9]+ is already traced by process [0-9]+'
assert_contains second-tracer-second 'ptrace: Inappropriate ioctl for device\.'
finish_gdb_bg second-tracer-first 0
assert_contains second-tracer-first '\[Inferior 1 \(process [0-9]+\) detached\]'
wait_target_exit second-tracer 80
assert_target_rc second-tracer 0
assert_inferior_count second-tracer '^TICK=' 40
assert_inferior_count second-tracer '^DONE pid=[0-9]+ ticks=40 signals=0$' 1

# 场景 11：暂停期间发送 SIGUSR1 不立即处理，detach 恢复后才进入 handler
start_target signal-pending 30 100
sig_pid=$(read_pid signal-pending)
start_gdb_bg signal-pending "${COMMON[@]}" -p "$sig_pid" \
  -ex "shell sleep 0.5; kill -USR1 $sig_pid" -ex 'shell sleep 0.8' -ex 'detach'
sleep 1.1
sig_while=$(grep -c '^SIGNAL=' "$SCEN/signal-pending.inferior.out" || true)
printf 'SIGNAL_HOLD scenario=signal-pending while_attached_signal_lines=%s last_output=%s\n' \
  "$sig_while" "$(tail -n 1 "$SCEN/signal-pending.inferior.out")"
if [[ "$sig_while" == "0" ]]; then
    pass "signal-pending no_handler_while_attached"
else
    fail "signal-pending handler_ran_while_attached count=$sig_while"
fi
finish_gdb_bg signal-pending 0
wait_target_exit signal-pending 80
assert_target_rc signal-pending 0
assert_inferior_count signal-pending '^TICK=' 30
assert_inferior_count signal-pending '^DONE pid=[0-9]+ ticks=30 signals=1$' 1
assert_inferior_count signal-pending '^SIGNAL=SIGUSR1 count=1 t_ms=[0-9]+ pid=[0-9]+$' 1
sig_ms=$(sed -n 's/^SIGNAL=SIGUSR1 count=1 t_ms=\([0-9][0-9]*\).*/\1/p' "$SCEN/signal-pending.inferior.out" | head -n 1)
printf 'SIGNAL_OBSERVE scenario=signal-pending delivered_t_ms=%s attach_hold_ms=1300\n' "$sig_ms"
if [[ "$sig_ms" =~ ^[0-9]+$ ]] && [[ "$sig_ms" -ge 1000 ]]; then
    pass "signal-pending delivered_after_detach t_ms=$sig_ms"
else
    fail "signal-pending delivered_t_ms=$sig_ms expected>=1000"
fi
sig_line=$(grep -n '^SIGNAL=' "$SCEN/signal-pending.inferior.out" | head -n 1 | cut -d: -f1)
tick5_line=$(grep -n '^TICK=05 ' "$SCEN/signal-pending.inferior.out" | head -n 1 | cut -d: -f1)
if [[ -n "$sig_line" && -n "$tick5_line" && "$sig_line" -lt "$tick5_line" ]]; then
    pass "signal-pending signal_before_next_tick"
else
    fail "signal-pending signal_order sig_line=$sig_line tick5_line=$tick5_line"
fi

# 场景 12：非 batch 交互模式下的 attach/detach 文本和自动读取可执行文件
start_target nonbatch 20 100
nonbatch_pid=$(read_pid nonbatch)
printf '\n===== SCENARIO nonbatch =====\n'
printf '$ gdb -q -nx -p %s -ex detach -ex quit < /dev/null\n' "$nonbatch_pid"
( gdb -q -nx -p "$nonbatch_pid" -ex 'set debuginfod enabled off' -ex 'detach' -ex 'quit' \
    < /dev/null > "$SCEN/nonbatch.out" 2>&1 )
nonbatch_rc=$?
cat "$SCEN/nonbatch.out"
record_gdb_rc nonbatch "$nonbatch_rc" 0
assert_contains nonbatch 'Attaching to process [0-9]+'
assert_contains nonbatch 'Reading symbols from .*attach_target'
assert_contains nonbatch 'Detaching from program: .*attach_target, process [0-9]+'
assert_contains nonbatch '\[Inferior 1 \(process [0-9]+\) detached\]'
wait_target_exit nonbatch 60
assert_target_rc nonbatch 0
assert_inferior_count nonbatch '^TICK=' 20
assert_inferior_count nonbatch '^DONE pid=[0-9]+ ticks=20 signals=0$' 1

printf '\nCHECKS_TOTAL=%d FAILURES=%d\n' "$CHECKS" "$FAILURES"
if [[ "$FAILURES" -eq 0 ]]; then
    echo 'ALL_GDB_ATTACH_ASSERTIONS_PASSED'
    exit 0
fi
echo 'GDB_ATTACH_ASSERTIONS_FAILED'
exit 1
