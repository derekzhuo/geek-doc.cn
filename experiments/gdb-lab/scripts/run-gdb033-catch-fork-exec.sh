#!/usr/bin/env bash
# GDB-033: catch fork / vfork / exec 与进程诞生现场实测脚本
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/catch-fork-exec"
SCEN="$CTX/scenarios"
BIN="$CTX/catch_fork_exec_probe"
SRC="src/catch_fork_exec_probe.c"
CFLAGS=(-g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer)
export CC="${CC:-gcc}"
export DEBUGINFOD_URLS=

printf '$ bash scripts/run-gdb033-catch-fork-exec.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
uname -r
gdb --version | head -n 1
"$CC" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release
printf 'CC=%s\n' "$CC"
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
fail() { printf 'ASSERT_FAILED %s\n' "$1"; FAILURES=$((FAILURES + 1)); }
pass() { CHECKS=$((CHECKS + 1)); printf 'ASSERT_OK %s\n' "$1"; }
assert_contains() {
    local name="$1" pattern="$2"
    if grep -Eq -- "$pattern" "$SCEN/$name.out"; then pass "$name contains=$pattern"
    else fail "$name missing_regex=$pattern"; fi
}
assert_absent() {
    local name="$1" pattern="$2"
    if grep -Eq -- "$pattern" "$SCEN/$name.out"; then fail "$name unexpected_regex=$pattern"
    else pass "$name absent=$pattern"; fi
}

GDB_BASE=(-q -nx -batch
  -ex "set pagination off"
  -ex "set debuginfod enabled off"
  -ex "set confirm off"
  -ex "set print thread-events off"
  -ex "set trace-commands on")

run_case() {
    local name="$1"; shift
    gdb "${GDB_BASE[@]}" "$@" --args "$BIN" "${CASE_ARGS[@]}" 2>&1 | tee "$SCEN/$name.out"
    local rc=${PIPESTATUS[0]}
    printf '[gdb_exit=%s] case=%s\n' "$rc" "$name" >> "$SCEN/$name.out"
    local want_rc="${EXPECT_RC:-0}"
    if [[ "$rc" != "$want_rc" ]]; then fail "$name gdb_exit=$rc want=$want_rc"; fi
}

CASE_ARGS=(fork)
run_case defaults \
  -ex 'show follow-fork-mode' \
  -ex 'show detach-on-fork'
assert_contains defaults 'Debugger response to a program call of fork or vfork is "parent"'
assert_contains defaults 'Whether gdb will detach the child of a fork is on'

CASE_ARGS=(fork)
run_case fork_parent \
  -ex 'catch fork' \
  -ex 'info breakpoints' \
  -ex 'run fork' \
  -ex 'bt 4' \
  -ex 'finish' \
  -ex 'p/x $rax' \
  -ex 'continue' \
  -ex 'info breakpoints'
assert_contains fork_parent 'Catchpoint 1 \(fork\)'
assert_contains fork_parent '1       catchpoint     keep y              fork'
assert_contains fork_parent 'Catchpoint 1 \(forked process [0-9]+\), 0x[0-9a-f]+ in _Fork \(\) from .*/libc\.so\.6'
assert_contains fork_parent '#1  0x[0-9a-f]+ in fork \(\) from .*/libc\.so\.6'
assert_contains fork_parent '#2  0x[0-9a-f]+ in main \(argc=2, argv=.*\) at src/catch_fork_exec_probe\.c:35'
assert_contains fork_parent 'FORK_CHILD pid='
assert_contains fork_parent '\[Detaching after fork from child process [0-9]+\]'
assert_contains fork_parent '\$1 = 0x[0-9a-f]+'
assert_contains fork_parent 'FORK_PARENT pid='
assert_contains fork_parent 'catchpoint already hit 1 time'

CASE_ARGS=(fork)
run_case fork_follow_child \
  -ex 'set follow-fork-mode child' \
  -ex 'catch fork' \
  -ex 'run fork' \
  -ex 'bt 3' \
  -ex 'info inferior' \
  -ex 'continue'
assert_contains fork_follow_child '\[Attaching after .* fork to child process [0-9]+\]'
assert_contains fork_follow_child '\[Detaching after fork from parent process [0-9]+\]'
assert_contains fork_follow_child 'Catchpoint 1 \(forked process [0-9]+\)'
assert_contains fork_follow_child 'FORK_CHILD pid='

CASE_ARGS=(vfork)
run_case vfork_parent \
  -ex 'catch vfork' \
  -ex 'info breakpoints' \
  -ex 'run vfork' \
  -ex 'bt 3' \
  -ex 'continue' \
  -ex 'info breakpoints'
assert_contains vfork_parent 'Catchpoint 1 \(vfork\)'
assert_contains vfork_parent '1       catchpoint     keep y              vfork'
assert_contains vfork_parent 'Catchpoint 1 \(vforked process [0-9]+\), 0x[0-9a-f]+ in vfork \(\) from .*/libc\.so\.6'
assert_contains vfork_parent '#1  0x[0-9a-f]+ in main \(argc=2, argv=.*\) at src/catch_fork_exec_probe\.c:47'
assert_contains vfork_parent '\[Detaching after vfork from child process [0-9]+\]'
assert_contains vfork_parent 'VFORK_CHILD pid='
assert_contains vfork_parent 'VFORK_PARENT pid='
assert_contains vfork_parent 'catchpoint already hit 1 time'

CASE_ARGS=(exec)
run_case exec_default_negative \
  -ex 'catch exec' \
  -ex 'run exec' \
  -ex 'info breakpoints'
assert_contains exec_default_negative 'Catchpoint 1 \(exec\)'
assert_contains exec_default_negative '\[Detaching after fork from child process [0-9]+\]'
assert_contains exec_default_negative 'EXEC_BEFORE pid='
assert_contains exec_default_negative 'EXEC_CHILD_DONE'
assert_contains exec_default_negative 'EXEC_PARENT pid='
assert_absent exec_default_negative 'hit Catchpoint 1 \(exec'
assert_absent exec_default_negative 'catchpoint already hit'

CASE_ARGS=(exec)
run_case exec_follow_child \
  -ex 'set follow-fork-mode child' \
  -ex 'catch exec' \
  -ex 'info breakpoints' \
  -ex 'run exec' \
  -ex 'bt 4' \
  -ex 'continue' \
  -ex 'info breakpoints'
assert_contains exec_follow_child '1       catchpoint     keep y              exec'
assert_contains exec_follow_child '\[Attaching after .* fork to child process [0-9]+\]'
assert_contains exec_follow_child 'EXEC_BEFORE pid='
assert_contains exec_follow_child 'is executing new program: /usr/bin/dash'
assert_contains exec_follow_child 'Thread .* hit Catchpoint 1 \(exec.d /usr/bin/dash\), 0x[0-9a-f]+ in \?\? \(\) from /lib64/ld-linux-x86-64\.so\.2'
assert_contains exec_follow_child 'EXEC_CHILD_DONE'
assert_contains exec_follow_child 'catchpoint already hit 1 time'

CASE_ARGS=(quiet)
run_case quiet_negative \
  -ex 'catch fork' \
  -ex 'catch vfork' \
  -ex 'catch exec' \
  -ex 'run quiet' \
  -ex 'info breakpoints'
assert_contains quiet_negative 'QUIET_PROBE v='
assert_absent quiet_negative 'Catchpoint [0-9]+ \(forked process'
assert_absent quiet_negative 'Catchpoint [0-9]+ \(vforked process'
assert_absent quiet_negative 'hit Catchpoint 3 \(exec'
assert_absent quiet_negative 'catchpoint already hit'

CASE_ARGS=(quiet)
EXPECT_RC=1
run_case bad_command_negative \
  -ex 'catch foobar'
EXPECT_RC=0
assert_contains bad_command_negative 'Undefined catch command: "foobar"\.  Try "help catch"\.'
assert_absent bad_command_negative 'Catchpoint 1'

printf 'ALL_CATCH_FORK_EXEC_ASSERTIONS checks=%s failures=%s\n' "$CHECKS" "$FAILURES"
date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
if [[ "$FAILURES" != 0 ]]; then exit 1; fi
