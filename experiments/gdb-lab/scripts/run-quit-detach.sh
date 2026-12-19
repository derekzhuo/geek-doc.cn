#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/quit-detach"
SCEN="$CTX/scenarios"
BIN="$CTX/process_lifecycle"
SRC="src/process_lifecycle.c"
EXPECTED_CFLAGS="-g -O0 -Wall -Wextra -fno-omit-frame-pointer"
export CC="${CC:-gcc}"

printf '$ bash scripts/run-quit-detach.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release

rm -rf "$CTX"
mkdir -p "$SCEN"
make quit-detach-bin CC="$CC" CFLAGS="$EXPECTED_CFLAGS" || exit 1

OBSERVE_LINE=$(grep -n -F 'lifecycle_observe(pid);' "$SRC" | head -n 1 | cut -d: -f1)
if [[ -z "$OBSERVE_LINE" ]]; then
    echo "SOURCE_LINE_MISSING observe=$OBSERVE_LINE"
    exit 1
fi
printf 'SOURCE_LINES observe_call=%s breakpoint=lifecycle_observe\n' "$OBSERVE_LINE"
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

pid_file_rel() {
    local name="$1"
    printf 'build/quit-detach/scenarios/%s.pid' "$name"
}

pid_file_abs() {
    local name="$1"
    printf '%s/%s.pid' "$SCEN" "$name"
}

inferior_file_rel() {
    local name="$1"
    printf 'build/quit-detach/scenarios/%s.inferior.out' "$name"
}

record_inferior() {
    local scenario="$1"
    shift
    local label file
    for label in "$@"; do
        file="$SCEN/$label.inferior.out"
        if [[ ! -f "$file" ]]; then
            fail "$label inferior_output_missing"
            continue
        fi
        printf '\n===== INFERIOR OUTPUT %s (separate stdout) =====\n' "$label" | tee -a "$SCEN/$scenario.out"
        cat "$file" | tee -a "$SCEN/$scenario.out"
    done
}

read_pid() {
    local name="$1"
    local file
    file=$(pid_file_abs "$name")
    if [[ ! -r "$file" ]]; then
        return 1
    fi
    local pid
    pid=$(tr -d '[:space:]' < "$file")
    if [[ ! "$pid" =~ ^[0-9]+$ ]]; then
        return 1
    fi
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
    if [[ ! -r "/proc/$pid/cmdline" ]]; then
        return 1
    fi
    IFS= read -r -d '' argv0 < "/proc/$pid/cmdline" || true
    printf '%s\n' "$argv0"
}

process_starttime() {
    local pid="$1"
    local stat rest
    if [[ ! -r "/proc/$pid/stat" ]]; then
        return 1
    fi
    stat=$(<"/proc/$pid/stat")
    rest=${stat#*) }
    # After the comm field, state is field 1. starttime is overall field 22.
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

register_pid() {
    local name="$1"
    local require_alive="${2:-0}"
    local pid state argv0
    if ! pid=$(read_pid "$name"); then
        fail "$name pid_file_missing_or_invalid"
        return 1
    fi
    state=$(process_state "$pid")
    printf 'PID_OBSERVE scenario=%s pid=%s state=%s\n' "$name" "$pid" "$state"
    if [[ "$state" == "GONE" || "$state" == "Z" ]]; then
        if [[ "$require_alive" -eq 1 ]]; then
            fail "$name expected_live_inferior_after_gdb state=$state"
        else
            pass "$name pid_already_terminated pid=$pid"
        fi
        return 0
    fi
    argv0=$(process_argv0 "$pid")
    if verify_pid_identity "$name" "$pid" 1; then
        pass "$name pid_identity_verified pid=$pid"
    else
        fail "$name pid_identity_mismatch pid=$pid argv0=$argv0"
        return 1
    fi
    if [[ "$require_alive" -eq 1 ]]; then
        pass "$name process_alive_after_gdb state=$state"
    fi
}

wait_for_pid_exit() {
    local name="$1"
    local timeout="${2:-50}"
    local pid state i expected_start current_start
    if ! pid=$(read_pid "$name"); then
        fail "$name wait_pid_unavailable"
        return 1
    fi
    for ((i = 0; i < timeout; i++)); do
        state=$(process_state "$pid")
        if [[ "$state" == "GONE" || "$state" == "Z" ]]; then
            pass "$name process_exited pid=$pid state=$state"
            return 0
        fi
        if [[ -r "$SCEN/$name.start" ]]; then
            expected_start=$(<"$SCEN/$name.start")
            current_start=$(process_starttime "$pid" 2>/dev/null || true)
            if [[ -z "$current_start" || "$current_start" != "$expected_start" ]]; then
                fail "$name pid_identity_changed_while_waiting"
                return 1
            fi
        fi
        sleep 0.1
    done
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

run_gdb() {
    local name="$1"
    shift
    local out="$SCEN/$name.out"
    local expected_rc="${EXPECTED_GDB_RC:-0}"
    local -a gdb_cmd=(gdb)

    if command -v stdbuf >/dev/null 2>&1; then
        gdb_cmd=(stdbuf -o0 -e0 gdb)
    fi

    printf '\n===== SCENARIO %s =====\n' "$name"
    printf '$ gdb -q -nx -batch %s' "$BIN"
    printf ' %q' "$@"
    printf '\n'
    "${gdb_cmd[@]}" -q -nx -batch "$BIN" "$@" 2>&1 | tee "$out"
    local rc=${PIPESTATUS[0]}
    printf '[gdb_exit=%d]\n' "$rc"
    printf '%s\n' "$rc" > "$SCEN/$name.rc"

    local rc_ok=0
    if [[ "$expected_rc" == "any" ]]; then
        [[ "$rc" -eq 0 || "$rc" -eq 1 ]] && rc_ok=1
    else
        [[ "$rc" -eq "$expected_rc" ]] && rc_ok=1
    fi

    if [[ "$rc_ok" -eq 1 ]]; then
        pass "$name gdb_exit=$rc expected=$expected_rc"
    else
        fail "$name gdb_exit expected=$expected_rc actual=$rc"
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

assert_flat_regex() {
    local name="$1"
    local pattern="$2"
    local flat
    flat=$(tr '\n' ' ' < "$SCEN/$name.out")
    if grep -Eq "$pattern" <<<"$flat"; then
        pass "$name sequence=$pattern"
    else
        fail "$name missing_sequence=$pattern"
    fi
}

assert_normal_run_counts() {
    local name="$1"
    local starts="$2"
    assert_count "$name" '^LIFECYCLE_START ' "$starts"
    assert_count "$name" '^LIFECYCLE_OBSERVE ' "$starts"
    assert_count "$name" '^LIFECYCLE_TICK ' $((starts * 4))
    assert_count "$name" '^LIFECYCLE_DONE pid=[0-9]+ normal_return=0$' 1
}

COMMON=(-ex 'set pagination off' -ex 'set debuginfod enabled off' -ex 'set confirm on' -ex 'set trace-commands on')
AT_OBSERVE=(-ex 'break lifecycle_observe' -ex 'run')
EXITED_OK='\[Inferior 1 \(process [0-9]+\) exited normally\]'

run_gdb help "${COMMON[@]}" \
    -ex 'help quit' \
    -ex 'help detach' \
    -ex 'help kill' \
    -ex 'show confirm'
assert_fixed help 'Usage: quit [EXPR] or exit [EXPR]'
assert_fixed help 'If a process, it is no longer traced, and it continues its execution.'
assert_fixed help 'Kill execution of program being debugged.'
assert_fixed help 'Whether to confirm potentially dangerous operations is on.'

run_gdb detach-no-inferior "${COMMON[@]}" \
    -ex 'info inferiors' \
    -ex 'detach' \
    -ex 'printf "AFTER_DETACH_WITHOUT_INFERIOR\n"' \
    -ex 'quit'
assert_fixed detach-no-inferior 'AFTER_DETACH_WITHOUT_INFERIOR'
assert_contains detach-no-inferior 'The program is not being run\.'

run_gdb kill-no-inferior "${COMMON[@]}" \
    -ex 'info inferiors' \
    -ex 'kill' \
    -ex 'printf "AFTER_KILL_WITHOUT_INFERIOR\n"' \
    -ex 'quit'
assert_fixed kill-no-inferior 'AFTER_KILL_WITHOUT_INFERIOR'
assert_contains kill-no-inferior 'The program is not being run\.'

run_gdb quit-no-inferior "${COMMON[@]}" \
    -ex 'quit' \
    -ex 'printf "QUIT_NO_INFERIOR_SHOULD_NOT_PRINT\n"'
assert_absent quit-no-inferior 'Quit anyway'
assert_absent quit-no-inferior 'QUIT_NO_INFERIOR_SHOULD_NOT_PRINT'

EXPECTED_GDB_RC=7 run_gdb quit-exit-code "${COMMON[@]}" -ex 'quit 7'

run_gdb detach-active "${COMMON[@]}" \
    -ex 'break lifecycle_observe' \
    -ex "run --pid-file $(pid_file_rel detach-active) > $(inferior_file_rel detach-active)" \
    -ex 'info inferiors' \
    -ex 'detach' \
    -ex 'info inferiors' \
    -ex 'quit'
register_pid detach-active 0
wait_for_pid_exit detach-active 60
record_inferior detach-active detach-active
assert_contains detach-active '\[Inferior 1 \(process [0-9]+\) detached\]'
assert_absent detach-active 'Quit anyway'
assert_flat_regex detach-active 'Breakpoint 1, lifecycle_observe.*\+detach.*\[Inferior 1 \(process [0-9]+\) detached\].*\+info inferiors'
assert_normal_run_counts detach-active 1

run_gdb kill-then-rerun "${COMMON[@]}" \
    -ex 'break lifecycle_observe' \
    -ex "run --pid-file $(pid_file_rel kill-then-rerun-first) > $(inferior_file_rel kill-then-rerun-first)" \
    -ex 'info inferiors' \
    -ex 'kill' \
    -ex 'info inferiors' \
    -ex "run --pid-file $(pid_file_rel kill-then-rerun-second) > $(inferior_file_rel kill-then-rerun-second)" \
    -ex 'continue' \
    -ex 'info inferiors' \
    -ex 'quit'
register_pid kill-then-rerun-first 0
register_pid kill-then-rerun-second 0
wait_for_pid_exit kill-then-rerun-first 20
wait_for_pid_exit kill-then-rerun-second 20
record_inferior kill-then-rerun kill-then-rerun-first kill-then-rerun-second
assert_contains kill-then-rerun 'Kill the program being debugged\? \(y or n\)'
assert_contains kill-then-rerun '\[answered Y; input not from terminal\]'
assert_contains kill-then-rerun "$EXITED_OK"
assert_flat_regex kill-then-rerun '\+kill.*\[Inferior 1 \(process [0-9]+\) killed\].*\+run --pid-file .*kill-then-rerun-second.pid.*\+continue.*\[Inferior 1 \(process [0-9]+\) exited normally\]'
assert_count kill-then-rerun '^LIFECYCLE_START ' 2
assert_count kill-then-rerun '^LIFECYCLE_OBSERVE ' 1
assert_count kill-then-rerun '^LIFECYCLE_TICK ' 4
assert_count kill-then-rerun '^LIFECYCLE_DONE pid=[0-9]+ normal_return=0$' 1

run_gdb quit-active-batch "${COMMON[@]}" \
    -ex 'break lifecycle_observe' \
    -ex "run --pid-file $(pid_file_rel quit-active-batch) > $(inferior_file_rel quit-active-batch)" \
    -ex 'quit' \
    -ex 'printf "QUIT_ACTIVE_SHOULD_NOT_PRINT\n"'
register_pid quit-active-batch 0
wait_for_pid_exit quit-active-batch 20
record_inferior quit-active-batch quit-active-batch
assert_contains quit-active-batch 'A debugging session is active\.'
assert_contains quit-active-batch 'Inferior 1 \[process [0-9]+\] will be killed\.'
assert_contains quit-active-batch 'Quit anyway\? \(y or n\)'
assert_contains quit-active-batch '\[answered Y; input not from terminal\]'
assert_absent quit-active-batch 'QUIT_ACTIVE_SHOULD_NOT_PRINT'
assert_count quit-active-batch '^LIFECYCLE_START ' 1
assert_count quit-active-batch '^LIFECYCLE_OBSERVE ' 0
assert_count quit-active-batch '^LIFECYCLE_TICK ' 0
assert_count quit-active-batch '^LIFECYCLE_DONE ' 0

run_gdb quit-active-confirm-off "${COMMON[@]}" \
    -ex 'set confirm off' \
    -ex 'break lifecycle_observe' \
    -ex "run --pid-file $(pid_file_rel quit-active-confirm-off) > $(inferior_file_rel quit-active-confirm-off)" \
    -ex 'quit'
register_pid quit-active-confirm-off 0
wait_for_pid_exit quit-active-confirm-off 20
record_inferior quit-active-confirm-off quit-active-confirm-off
assert_absent quit-active-confirm-off 'Quit anyway'
assert_count quit-active-confirm-off '^LIFECYCLE_DONE ' 0

EXPECTED_GDB_RC=7 run_gdb quit-active-expr "${COMMON[@]}" \
    -ex 'break lifecycle_observe' \
    -ex "run --pid-file $(pid_file_rel quit-active-expr) > $(inferior_file_rel quit-active-expr)" \
    -ex 'quit 7'
register_pid quit-active-expr 0
wait_for_pid_exit quit-active-expr 20
record_inferior quit-active-expr quit-active-expr
assert_contains quit-active-expr 'Quit anyway\? \(y or n\)'
assert_count quit-active-expr '^LIFECYCLE_DONE ' 0

run_pty_scenario() {
    local name="$1"
    local input="$2"
    shift 2
    local out="$SCEN/$name.out"
    local rc
    local -a gdb_args=(-q -nx "$BIN")
    local arg cmd

    for arg in "$@"; do
        gdb_args+=(-ex "$arg")
    done
    printf -v cmd '%q ' gdb "${gdb_args[@]}"

    printf '\n===== SCENARIO %s (real PTY via script) =====\n' "$name"
    printf '$ printf input | script -q -e -c %q /dev/null\n' "$cmd"
    printf 'PTY_INPUT_BEGIN\n%sPTY_INPUT_END\n' "$input"
    printf '%b' "$input" | script -q -e -c "$cmd" /dev/null 2>&1 | tee "$out"
    rc=${PIPESTATUS[1]}
    printf '[gdb_exit=%d]\n' "$rc"
    printf '%s\n' "$rc" > "$SCEN/$name.rc"
    if [[ "$rc" -eq 0 ]]; then
        pass "$name gdb_exit=0"
    else
        fail "$name gdb_exit expected=0 actual=$rc"
    fi
}

run_pty_scenario pty-quit-decline 'quit\nn\ninfo inferiors\ndetach\nshell sleep 4\nquit\n' \
    'set pagination off' \
    'set debuginfod enabled off' \
    'set confirm on' \
    'set trace-commands on' \
    'break lifecycle_observe' \
    "run --pid-file $(pid_file_rel pty-quit-decline) > $(inferior_file_rel pty-quit-decline)"
register_pid pty-quit-decline 0
wait_for_pid_exit pty-quit-decline 60
record_inferior pty-quit-decline pty-quit-decline
assert_contains pty-quit-decline 'Quit anyway\? \(y or n\)'
assert_absent pty-quit-decline 'answered Y; input not from terminal'
assert_fixed pty-quit-decline 'Not confirmed.'
assert_contains pty-quit-decline '\[Inferior 1 \(process [0-9]+\) detached\]'
assert_normal_run_counts pty-quit-decline 1

run_pty_scenario pty-quit-accept 'quit\ny\n' \
    'set pagination off' \
    'set debuginfod enabled off' \
    'set confirm on' \
    'break lifecycle_observe' \
    "run --pid-file $(pid_file_rel pty-quit-accept) > $(inferior_file_rel pty-quit-accept)"
register_pid pty-quit-accept 0
wait_for_pid_exit pty-quit-accept 20
record_inferior pty-quit-accept pty-quit-accept
assert_contains pty-quit-accept 'Quit anyway\? \(y or n\)'
assert_absent pty-quit-accept 'answered Y; input not from terminal'
assert_count pty-quit-accept '^LIFECYCLE_DONE ' 0

printf '\n===== GDB EXIT CODE SUMMARY =====\n'
for name in detach-no-inferior kill-no-inferior quit-no-inferior quit-exit-code \
            detach-active kill-then-rerun quit-active-batch \
            quit-active-confirm-off quit-active-expr \
            pty-quit-decline pty-quit-accept; do
    if [[ -r "$SCEN/$name.rc" ]]; then
        printf 'EXIT_CODE %s=%s\n' "$name" "$(<"$SCEN/$name.rc")"
    fi
done

printf '\n===== FINAL SUMMARY =====\n'
if [[ "$FAILURES" -ne 0 ]]; then
    printf 'QUIT_DETACH_FAILED failures=%d checks=%d\n' "$FAILURES" "$CHECKS"
    exit 1
fi
date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf 'ALL_QUIT_DETACH_ASSERTIONS_PASSED\n'
printf 'FAILURE_COUNT=0 CHECK_COUNT=%d\n' "$CHECKS"
printf 'SUMMARY no_inferior_detach_kill quit_without_inferior quit_exit_expression detach_resumes kill_rerun quit_active_batch confirm_off quit_exit_expression_active pty_decline_continue_detach pty_accept_kill\n'
