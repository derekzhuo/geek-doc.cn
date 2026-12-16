#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
BUILD="$LAB/build"
BIN="$BUILD/start_run_context"
CTX="$BUILD/start-run-context"
SCEN="$CTX/scenarios"
GDB_DIR="$CTX/gdb-dir"
INFERIOR_DIR="$CTX/inferior-dir"
EXPECTED_CFLAGS="-g -O0 -Wall -Wextra -fno-omit-frame-pointer"
CFLAGS="${CFLAGS:-$EXPECTED_CFLAGS}"
export CC="${CC:-gcc}"
export CFLAGS
LAST_RC=""

printf '$ bash scripts/run-start-run-context.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
ldd --version | head -n 1
cat /etc/os-release | head -n 6

rm -rf "$CTX"
mkdir -p "$SCEN" "$GDB_DIR" "$INFERIOR_DIR"
printf 'context-file-content\n' > "$INFERIOR_DIR/context.txt"
rm -f "$BIN"
make start-run-context-bin || exit 1

# These variables form the controlled parent environment. GDB_CTX_ADDED and
# GDB_CTX_BLANK must initially be absent; GDB_CTX_EMPTY must be present but empty.
export GDB_CTX_PARENT="from-shell"
export GDB_CTX_REMOVE="remove-me"
export GDB_CTX_EMPTY=""
unset GDB_CTX_ADDED GDB_CTX_BLANK GDB_CTX_UNSET

run_gdb() {
    local name="$1"
    shift
    local out="$SCEN/$name.out"

    printf '\n$ gdb -q -nx -batch %q' "$BIN"
    printf ' %q' "$@"
    printf '\n'
    gdb -q -nx -batch "$BIN" "$@" 2>&1 | tee "$out"
    local rc=${PIPESTATUS[0]}
    printf '[gdb_exit=%d]\n' "$rc"
    printf '%s\n' "$rc" > "$SCEN/$name.rc"
    LAST_RC="$rc"
}

expect_gdb_rc() {
    local name="$1"
    local expected="$2"
    local actual
    actual=$(<"$SCEN/$name.rc")
    if [[ "$actual" != "$expected" ]]; then
        echo "ASSERT_FAILED $name expected_gdb_exit=$expected actual=$actual"
        exit 1
    fi
    printf 'ASSERT_OK %s gdb_exit=%s\n' "$name" "$actual"
}

assert_contains() {
    local name="$1"
    local pattern="$2"
    local file="$SCEN/$name.out"
    if ! grep -Eq "$pattern" "$file"; then
        echo "ASSERT_FAILED $name missing_regex=$pattern"
        exit 1
    fi
    printf 'ASSERT_OK %s contains=%s\n' "$name" "$pattern"
}

assert_fixed() {
    local name="$1"
    local text="$2"
    local file="$SCEN/$name.out"
    if ! grep -Fq -- "$text" "$file"; then
        echo "ASSERT_FAILED $name missing_text=$text"
        exit 1
    fi
    printf 'ASSERT_OK %s fixed=%s\n' "$name" "$text"
}

assert_not_contains() {
    local name="$1"
    local pattern="$2"
    local file="$SCEN/$name.out"
    if grep -Eq "$pattern" "$file"; then
        echo "ASSERT_FAILED $name unexpected_regex=$pattern"
        exit 1
    fi
    printf 'ASSERT_OK %s absent=%s\n' "$name" "$pattern"
}

assert_count() {
    local name="$1"
    local pattern="$2"
    local expected="$3"
    local actual
    actual=$(grep -Ec "$pattern" "$SCEN/$name.out" || true)
    if [[ "$actual" != "$expected" ]]; then
        echo "ASSERT_FAILED $name count pattern=$pattern expected=$expected actual=$actual"
        exit 1
    fi
    printf 'ASSERT_OK %s count=%s value=%s\n' "$name" "$expected" "$pattern"
}

assert_order() {
    local name="$1"
    local first="$2"
    local second="$3"
    local first_line second_line
    first_line=$(grep -n -m1 -E "$first" "$SCEN/$name.out" | cut -d: -f1)
    second_line=$(grep -n -m1 -E "$second" "$SCEN/$name.out" | cut -d: -f1)
    if [[ -z "$first_line" || -z "$second_line" || "$first_line" -ge "$second_line" ]]; then
        echo "ASSERT_FAILED $name order first=$first second=$second lines=$first_line,$second_line"
        exit 1
    fi
    printf 'ASSERT_OK %s order=%s@%s before %s@%s\n' \
        "$name" "$first" "$first_line" "$second" "$second_line"
}

echo
echo '===== 1. start stops at main through a temporary breakpoint ====='
run_gdb start-main \
    -ex 'set pagination off' \
    -ex 'start alpha "two words" ""' \
    -ex 'show args' \
    -ex 'print argc' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'info breakpoints'
expect_gdb_rc start-main 0
assert_contains start-main 'Temporary breakpoint 1 at'
assert_contains start-main 'Temporary breakpoint 1, main \(argc=4'
assert_contains start-main '\$1 = 4'
assert_contains start-main 'Argument list to give program being debugged'
assert_contains start-main 'No breakpoints, watchpoints, tracepoints, or catchpoints\.'
assert_contains start-main 'CONTEXT_ARGC=4'
assert_fixed start-main 'CONTEXT_ARG[1]=<alpha>'
assert_fixed start-main 'CONTEXT_ARG[2]=<two words>'
assert_fixed start-main 'CONTEXT_ARG[3]=<>'
assert_order start-main 'Temporary breakpoint 1, main' '^CONTEXT_BEGIN'
assert_order start-main '\$1 = 4' 'No breakpoints, watchpoints, tracepoints, or catchpoints\.'
assert_order start-main '^CONTEXT_DONE' 'exited normally'

echo
echo '===== 2. run without a breakpoint runs to completion and reuses args ====='
run_gdb run-reuses-args \
    -ex 'set pagination off' \
    -ex 'run beta' \
    -ex 'show args' \
    -ex 'run gamma' \
    -ex 'show args' \
    -ex 'run' \
    -ex 'show args'
expect_gdb_rc run-reuses-args 0
assert_count run-reuses-args '^CONTEXT_BEGIN' 3
assert_count run-reuses-args '^CONTEXT_ARG\[1\]=<beta>' 1
assert_count run-reuses-args '^CONTEXT_ARG\[1\]=<gamma>' 2
assert_order run-reuses-args '^CONTEXT_ARG\[1\]=<beta>' '^CONTEXT_ARG\[1\]=<gamma>'
assert_contains run-reuses-args 'Argument list to give program being debugged'
assert_not_contains run-reuses-args 'Temporary breakpoint [0-9]+, main'
assert_not_contains run-reuses-args 'Breakpoint [0-9]+, context_entry'
assert_count run-reuses-args 'exited normally' 3

echo
echo '===== 3. run respects an ordinary pre-existing breakpoint ====='
run_gdb run-existing-breakpoint \
    -ex 'set pagination off' \
    -ex 'break context_entry' \
    -ex 'run gamma' \
    -ex 'print argc' \
    -ex 'info breakpoints' \
    -ex 'continue'
expect_gdb_rc run-existing-breakpoint 0
assert_contains run-existing-breakpoint 'Breakpoint 1, context_entry'
assert_contains run-existing-breakpoint '\$1 = 2'
assert_contains run-existing-breakpoint 'breakpoint already hit 1 time'
assert_not_contains run-existing-breakpoint 'stop only once'
assert_order run-existing-breakpoint 'Breakpoint 1, context_entry' '^CONTEXT_BEGIN'
assert_order run-existing-breakpoint '^CONTEXT_DONE' 'exited normally'

echo
echo '===== 4. set args replaces the list; bare set args clears it ====='
run_gdb set-args-replace \
    -ex 'set args delta "blue green" ""' \
    -ex 'show args' \
    -ex 'run'
expect_gdb_rc set-args-replace 0
assert_contains set-args-replace '^CONTEXT_ARGC=4'
assert_fixed set-args-replace 'CONTEXT_ARG[1]=<delta>'
assert_fixed set-args-replace 'CONTEXT_ARG[2]=<blue green>'
assert_fixed set-args-replace 'CONTEXT_ARG[3]=<>'
assert_contains set-args-replace 'Argument list to give program being debugged'

run_gdb set-args-clear \
    -ex 'set args old-value' \
    -ex 'set args' \
    -ex 'show args' \
    -ex 'run'
expect_gdb_rc set-args-clear 0
assert_contains set-args-clear '^CONTEXT_ARGC=1'
assert_not_contains set-args-clear '^CONTEXT_ARG\[1\]='
assert_contains set-args-clear 'Argument list to give program being debugged when it is started is ""\.'

echo
echo '===== 5. environment inheritance before GDB modifications ====='
run_gdb environment-inherit \
    -ex 'show environment GDB_CTX_PARENT' \
    -ex 'show environment GDB_CTX_REMOVE' \
    -ex 'run'
expect_gdb_rc environment-inherit 0
assert_contains environment-inherit 'GDB_CTX_PARENT = from-shell'
assert_contains environment-inherit 'GDB_CTX_REMOVE = remove-me'
assert_contains environment-inherit 'ENV_STATE GDB_CTX_PARENT=VALUE:<from-shell>'
assert_contains environment-inherit 'ENV_STATE GDB_CTX_REMOVE=VALUE:<remove-me>'
assert_contains environment-inherit 'ENV_STATE GDB_CTX_ADDED=UNSET'
assert_contains environment-inherit 'ENV_STATE GDB_CTX_EMPTY=EMPTY'

echo
echo '===== 6. set/unset environment distinguish changed, empty and absent ====='
run_gdb environment-modify \
    -ex 'set environment GDB_CTX_PARENT changed-by-gdb' \
    -ex 'set environment GDB_CTX_ADDED hello' \
    -ex 'set environment GDB_CTX_BLANK=' \
    -ex 'unset environment GDB_CTX_REMOVE' \
    -ex 'show environment GDB_CTX_PARENT' \
    -ex 'run' \
    -ex 'run'
expect_gdb_rc environment-modify 0
assert_contains environment-modify 'GDB_CTX_PARENT = changed-by-gdb'
assert_count environment-modify 'ENV_STATE GDB_CTX_PARENT=VALUE:<changed-by-gdb>' 2
assert_count environment-modify 'ENV_STATE GDB_CTX_REMOVE=UNSET' 2
assert_count environment-modify 'ENV_STATE GDB_CTX_ADDED=VALUE:<hello>' 2
assert_count environment-modify 'ENV_STATE GDB_CTX_BLANK=EMPTY' 2
assert_count environment-modify 'ENV_STATE GDB_CTX_EMPTY=EMPTY' 2
assert_count environment-modify 'exited normally' 2

echo
echo '===== 7. initial GDB and inferior working directories ====='
run_gdb cwd-initial \
    -ex 'pwd' \
    -ex 'show cwd' \
    -ex 'run'
expect_gdb_rc cwd-initial 0
assert_contains cwd-initial "Working directory $LAB"
assert_contains cwd-initial "You have not set the inferior's current working directory\."
assert_contains cwd-initial "INFERIOR_CWD=<$LAB>"

echo
echo '===== 8. cd changes the inherited inferior cwd; missing relative file returns 65 ====='
run_gdb cwd-cd-read-failure \
    -ex "cd $GDB_DIR" \
    -ex 'pwd' \
    -ex 'show cwd' \
    -ex 'set args --read context.txt' \
    -ex 'run'
expect_gdb_rc cwd-cd-read-failure 0
assert_contains cwd-cd-read-failure "Working directory $GDB_DIR"
assert_contains cwd-cd-read-failure "INFERIOR_CWD=<$GDB_DIR>"
assert_contains cwd-cd-read-failure 'READ_FAILED path=<context.txt> errno=2 reason=<No such file or directory>'
assert_contains cwd-cd-read-failure 'exited with code 0101'
assert_not_contains cwd-cd-read-failure 'READ_OK'

echo
echo '===== 9. set cwd controls inferior independently while pwd stays in gdb-dir ====='
run_gdb cwd-set-read-success \
    -ex "cd $GDB_DIR" \
    -ex "set cwd $INFERIOR_DIR" \
    -ex 'pwd' \
    -ex 'show cwd' \
    -ex 'set args --read context.txt' \
    -ex 'run' \
    -ex 'run'
expect_gdb_rc cwd-set-read-success 0
assert_contains cwd-set-read-success "Working directory $GDB_DIR"
assert_contains cwd-set-read-success "$INFERIOR_DIR"
assert_count cwd-set-read-success "INFERIOR_CWD=<$INFERIOR_DIR>" 2
assert_count cwd-set-read-success 'READ_OK path=<context.txt> content=<context-file-content>' 2
assert_count cwd-set-read-success 'exited normally' 2

echo
echo '===== 10. bare set cwd clears the explicit inferior directory ====='
run_gdb cwd-reset \
    -ex "cd $GDB_DIR" \
    -ex "set cwd $INFERIOR_DIR" \
    -ex 'set cwd' \
    -ex 'show cwd' \
    -ex 'set args --read context.txt' \
    -ex 'run'
expect_gdb_rc cwd-reset 0
assert_contains cwd-reset "You have not set the inferior's current working directory\."
assert_contains cwd-reset "INFERIOR_CWD=<$GDB_DIR>"
assert_contains cwd-reset 'READ_FAILED path=<context.txt>'
assert_contains cwd-reset 'exited with code 0101'

echo
echo '===== negative A: missing required path is an inferior failure, not a GDB failure ====='
run_gdb missing-required-path \
    -ex 'run --read' \
    -ex 'show args'
expect_gdb_rc missing-required-path 0
assert_contains missing-required-path 'MISSING_PATH usage: --read <relative-file>'
assert_contains missing-required-path 'CONTEXT_DONE missing_rc=64'
assert_contains missing-required-path 'exited with code 0100'
assert_not_contains missing-required-path 'READ_FAILED|READ_OK'
assert_contains missing-required-path 'Argument list to give program being debugged'

echo
echo '===== negative B: a nonexistent cd target is a GDB command error ====='
run_gdb missing-cd-target-last \
    -ex "cd $CTX/does-not-exist"
printf 'GDB_CD_LAST_EXIT=%s\n' "$LAST_RC"
expect_gdb_rc missing-cd-target-last 1
assert_contains missing-cd-target-last 'No such file or directory'

run_gdb missing-cd-target \
    -ex "cd $CTX/does-not-exist" \
    -ex 'printf "AFTER_CD_ERROR\n"'
printf 'GDB_CD_FOLLOWED_EXIT=%s\n' "$LAST_RC"
expect_gdb_rc missing-cd-target 0
assert_contains missing-cd-target 'No such file or directory'
assert_contains missing-cd-target '^AFTER_CD_ERROR$'

date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf 'ALL_START_RUN_CONTEXT_ASSERTIONS_PASSED\n'
printf 'SUMMARY start_main=ok run_completion=ok run_override_and_reuse=ok ordinary_breakpoint=ok args=ok env_persists_across_runs=ok cwd_persists_across_runs=ok missing_arg_inferior_exit=64 missing_file_inferior_exit=65 gdb_cd_error_last=1_followed_by_printf=0\n'
