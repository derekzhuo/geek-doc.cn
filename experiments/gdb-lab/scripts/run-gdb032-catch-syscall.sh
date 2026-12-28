#!/usr/bin/env bash
# GDB-032: catch syscall 跟踪系统调用入口和返回实测脚本
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/catch-syscall"
SCEN="$CTX/scenarios"
BIN="$CTX/catch_syscall_probe"
SRC="src/catch_syscall_probe.c"
CFLAGS=(-g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer)
export CC="${CC:-gcc}"
export DEBUGINFOD_URLS=

printf '$ bash scripts/run-gdb032-catch-syscall.sh\n'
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
assert_count() {
    local name="$1" pattern="$2" want="$3"
    local got
    got=$(grep -Ec -- "$pattern" "$SCEN/$name.out")
    if [[ "$got" == "$want" ]]; then pass "$name count($pattern)=$want"
    else fail "$name count($pattern)=$got want=$want"; fi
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

CASE_ARGS=(write)
run_case entry_return \
  -ex 'catch syscall write' \
  -ex 'info breakpoints' \
  -ex 'run write' \
  -ex 'bt 4' \
  -ex 'p/x $orig_rax' \
  -ex 'p $rax' \
  -ex 'continue' \
  -ex 'p/x $rax' \
  -ex 'continue' \
  -ex 'p/x $rax' \
  -ex 'continue' \
  -ex 'p/x $rax' \
  -ex 'continue' \
  -ex 'info breakpoints'
assert_contains entry_return "Catchpoint 1 \\(syscall 'write' \\[1\\]\\)"
assert_contains entry_return '1       catchpoint     keep y              syscall "write"'
assert_contains entry_return 'Catchpoint 1 \(call to syscall write\), 0x[0-9a-f]+ in write \(\) from .*/libc\.so\.6'
assert_contains entry_return '#1  0x[0-9a-f]+ in main \(argc=2, argv=.*\) at src/catch_syscall_probe\.c:33'
assert_contains entry_return '\$1 = 0x1'
assert_contains entry_return '\$2 = -38'
assert_contains entry_return 'SYSCALL_PROBE_WRITE'
assert_contains entry_return 'Catchpoint 1 \(returned from syscall write\), 0x[0-9a-f]+ in write \(\) from .*/libc\.so\.6'
assert_contains entry_return '\$3 = 0x14'
assert_contains entry_return 'WRITE_DONE n=20'
assert_contains entry_return '\$4 = 0xffffffffffffffda'
assert_contains entry_return '\$5 = 0x47'
assert_contains entry_return 'catchpoint already hit 4 times'
assert_count entry_return 'Catchpoint 1 \(call to syscall write\)' 2
assert_count entry_return 'Catchpoint 1 \(returned from syscall write\)' 2

CASE_ARGS=(write)
run_case number_form \
  -ex 'catch syscall 1' \
  -ex 'info breakpoints' \
  -ex 'run write' \
  -ex 'p/x $orig_rax' \
  -ex 'continue' \
  -ex 'continue' \
  -ex 'info breakpoints'
assert_contains number_form "Catchpoint 1 \\(syscall 'write' \\[1\\]\\)"
assert_contains number_form '1       catchpoint     keep y              syscall "write"'
assert_contains number_form 'Catchpoint 1 \(call to syscall write\)'
assert_contains number_form 'Catchpoint 1 \(returned from syscall write\)'
assert_contains number_form 'catchpoint already hit 3 times'

CASE_ARGS=(two)
run_case two_writes \
  -ex 'catch syscall write' \
  -ex 'run two' \
  -ex 'p/x $rax' \
  -ex 'continue' \
  -ex 'p/x $rax' \
  -ex 'continue' \
  -ex 'p/x $rax' \
  -ex 'continue' \
  -ex 'p/x $rax' \
  -ex 'continue' \
  -ex 'p/x $rax' \
  -ex 'continue' \
  -ex 'info breakpoints'
assert_contains two_writes 'SYSCALL_PROBE_WRITE'
assert_contains two_writes 'SYSCALL_PROBE_SECOND'
assert_contains two_writes 'TWO_DONE n1=20 n2=21'
assert_count two_writes 'Catchpoint 1 \(call to syscall write\)' 3
assert_count two_writes 'Catchpoint 1 \(returned from syscall write\)' 3
assert_contains two_writes 'catchpoint already hit 6 times'

CASE_ARGS=(quiet)
run_case quiet_negative \
  -ex 'catch syscall write' \
  -ex 'info breakpoints' \
  -ex 'run quiet' \
  -ex 'info breakpoints'
assert_contains quiet_negative 'catchpoint     keep y              syscall "write"'
assert_absent quiet_negative 'Catchpoint 1 \(call to syscall write\)'
assert_absent quiet_negative 'Catchpoint 1 \(returned from syscall write\)'
assert_absent quiet_negative 'catchpoint already hit'

CASE_ARGS=(quiet)
EXPECT_RC=1
run_case bad_name_negative \
  -ex 'catch syscall nosuchsyscall_xyz'
assert_contains bad_name_negative "Unknown syscall name 'nosuchsyscall_xyz'\\."
assert_absent bad_name_negative 'Catchpoint 1'

CASE_ARGS=(quiet)
EXPECT_RC=0
run_case bad_group_negative \
  -ex 'catch syscall file' \
  -ex 'info breakpoints'
assert_contains bad_group_negative "Unknown syscall name 'file'\\."
assert_contains bad_group_negative 'No breakpoints, watchpoints, tracepoints, or catchpoints.'

CASE_ARGS=(write)
run_case disabled_negative \
  -ex 'catch syscall write' \
  -ex 'disable 1' \
  -ex 'info breakpoints' \
  -ex 'run write'
assert_contains disabled_negative '1       catchpoint     keep n              syscall "write"'
assert_contains disabled_negative 'SYSCALL_PROBE_WRITE'
assert_contains disabled_negative 'WRITE_DONE n=20'
assert_absent disabled_negative 'Catchpoint 1 \(call to syscall write\)'

printf 'ALL_CATCH_SYSCALL_ASSERTIONS checks=%s failures=%s\n' "$CHECKS" "$FAILURES"
date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
if [[ "$FAILURES" != 0 ]]; then exit 1; fi
