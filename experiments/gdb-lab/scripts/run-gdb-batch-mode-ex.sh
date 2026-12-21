#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/batch-mode-ex"
SCEN="$CTX/scenarios"
BIN="$CTX/batch_probe"
EXPECTED_CFLAGS="-g -O0 -Wall -Wextra -fno-omit-frame-pointer"
export CC="${CC:-gcc}"
export DEBUGINFOD_URLS=

printf '$ bash scripts/run-gdb-batch-mode-ex.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release
printf 'EXPECTED_CFLAGS=%s\n' "$EXPECTED_CFLAGS"

rm -rf "$CTX"
mkdir -p "$SCEN"
make batch-mode-ex-bin CC="$CC" CFLAGS="$EXPECTED_CFLAGS" || exit 1

FAILURES=0
CHECKS=0

fail() {
    local message="$1"
    printf 'ASSERT_FAILED %s\n' "$message"
    FAILURES=$((FAILURES + 1))
}

pass() {
    local message="$1"
    CHECKS=$((CHECKS + 1))
    printf 'ASSERT_OK %s\n' "$message"
}

record_rc() {
    local name="$1"
    local expected="$2"
    local actual="$3"

    printf '[gdb_exit=%d]\n' "$actual"
    printf '%s\n' "$actual" > "$SCEN/$name.rc"
    if [[ "$actual" -eq "$expected" ]]; then
        pass "$name exit=$actual expected=$expected"
    else
        fail "$name exit expected=$expected actual=$actual"
    fi
}

run_gdb() {
    local name="$1"
    local expected_rc="$2"
    shift 2

    printf '\n===== SCENARIO %s =====\n' "$name"
    printf '$ gdb -q -nx -batch'
    printf ' %q' "$@"
    printf '\n'

    gdb -q -nx -batch "$@" > "$SCEN/$name.out" 2>&1
    local rc=$?
    cat "$SCEN/$name.out"
    record_rc "$name" "$expected_rc" "$rc"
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

assert_not_contains() {
    local name="$1"
    local pattern="$2"
    if grep -Eq "$pattern" "$SCEN/$name.out"; then
        fail "$name unexpected_regex=$pattern"
    else
        pass "$name absent=$pattern"
    fi
}

assert_count() {
    local name="$1"
    local pattern="$2"
    local expected="$3"
    local actual
    actual=$(grep -Ec "$pattern" "$SCEN/$name.out" || true)
    if [[ "$actual" -eq "$expected" ]]; then
        pass "$name count=$actual pattern=$pattern"
    else
        fail "$name count expected=$expected actual=$actual pattern=$pattern"
    fi
}

assert_order() {
    local name="$1"
    local first="$2"
    local second="$3"
    local first_line second_line

    first_line=$(grep -n -m1 -E "$first" "$SCEN/$name.out" | cut -d: -f1)
    second_line=$(grep -n -m1 -E "$second" "$SCEN/$name.out" | cut -d: -f1)
    if [[ "$first_line" =~ ^[0-9]+$ && "$second_line" =~ ^[0-9]+$ ]] \
       && [[ "$first_line" -lt "$second_line" ]]; then
        pass "$name order $first(line $first_line) before $second(line $second_line)"
    else
        fail "$name order $first(line ${first_line:-missing}) before $second(line ${second_line:-missing})"
    fi
}

# No startup command means no inferior creation.
run_gdb no_autorun 0 "$BIN"
assert_not_contains no_autorun 'PROGRAM_DONE|BEFORE_OBSERVE|Starting program'

# Repeated -ex commands run in order; quit truncates the remaining queue.
run_gdb ex_order 0 \
    -ex 'printf "EX_ONE\n"' \
    -ex 'printf "EX_TWO\n"' \
    -ex 'printf "EX_THREE\n"'
assert_order ex_order EX_ONE EX_TWO
assert_order ex_order EX_TWO EX_THREE

run_gdb quit7_truncates 7 \
    -ex 'printf "BEFORE_QUIT\n"' \
    -ex 'quit 7' \
    -ex 'printf "AFTER_QUIT\n"'
assert_contains quit7_truncates BEFORE_QUIT
assert_not_contains quit7_truncates AFTER_QUIT

# -x participates in command-line order and can hold multiline breakpoint commands.
run_gdb x_breakpoints 0 "$BIN" \
    -ex 'printf "EX_BEFORE_X\n"' \
    -x scripts/batch-breakpoints.gdb \
    -ex 'printf "EX_AFTER_X\n"'
assert_count x_breakpoints 'BP_HIT iteration=' 3
assert_contains x_breakpoints 'PROGRAM_DONE iterations=3'
assert_contains x_breakpoints 'exited normally'
assert_order x_breakpoints EX_BEFORE_X BP_HIT
assert_order x_breakpoints SCRIPT_AFTER_RUN EX_AFTER_X

# One continue from breakpoint 1 only runs to breakpoint 1's second hit.
run_gdb one_continue 0 "$BIN" \
    -ex 'break batch_observe' \
    -ex run \
    -ex 'info program' \
    -ex 'printf "FIRST_STOP iteration=%d\n", iteration' \
    -ex continue
assert_contains one_continue 'It stopped at breakpoint 1'
assert_contains one_continue 'FIRST_STOP iteration=1'
assert_contains one_continue 'BEFORE_OBSERVE iteration=2'
assert_not_contains one_continue 'OBSERVE_BODY iteration=2|PROGRAM_DONE'

# Disabling the breakpoint before continue lets this run finish.
run_gdb disable_then_continue 0 "$BIN" \
    -ex 'break batch_observe' \
    -ex run \
    -ex 'disable 1' \
    -ex continue
assert_contains disable_then_continue 'OBSERVE_BODY iteration=3'
assert_contains disable_then_continue 'PROGRAM_DONE iterations=3'
assert_contains disable_then_continue 'exited normally'

# Command errors can be followed by more -ex commands and a zero final status.
run_gdb error_mid 0 \
    -ex 'nosuch_batch_command_xyz' \
    -ex 'printf "AFTER_COMMAND_ERROR\n"'
assert_contains error_mid 'Undefined command: "nosuch_batch_command_xyz"'
assert_contains error_mid AFTER_COMMAND_ERROR

run_gdb error_last 1 \
    -ex 'printf "BEFORE_COMMAND_ERROR\n"' \
    -ex 'nosuch_batch_command_xyz'
assert_contains error_last BEFORE_COMMAND_ERROR
assert_contains error_last 'Undefined command: "nosuch_batch_command_xyz"'

# A sourced file stops at its own error; the next -ex still runs.
run_gdb x_error 1 -x scripts/batch-error.gdb
assert_contains x_error X_BEFORE_ERROR
assert_contains x_error 'Error in sourced command file'
assert_not_contains x_error X_AFTER_ERROR

run_gdb x_error_then_ex 0 \
    -x scripts/batch-error.gdb \
    -ex 'printf "EX_AFTER_X_ERROR\n"'
assert_contains x_error_then_ex 'Error in sourced command file'
assert_not_contains x_error_then_ex X_AFTER_ERROR
assert_contains x_error_then_ex EX_AFTER_X_ERROR

# Inferior exit status is separate from GDB's status.
run_gdb child7_default 0 -ex run --args "$BIN" --exit-code 7
assert_contains child7_default 'CHILD_EXIT pid=.* code=7'
assert_contains child7_default 'exited with code 07'

run_gdb child7_return 7 -return-child-result -ex run \
    --args "$BIN" --exit-code 7
assert_contains child7_return 'exited with code 07'

run_gdb child7_return_plain_quit 7 -return-child-result -ex run -ex quit \
    --args "$BIN" --exit-code 7
assert_contains child7_return_plain_quit 'exited with code 07'

run_gdb child7_return_quit0 0 -return-child-result -ex run -ex 'quit 0' \
    --args "$BIN" --exit-code 7
assert_contains child7_return_quit0 'exited with code 07'

run_gdb child7_return_quit9 9 -return-child-result -ex run -ex 'quit 9' \
    --args "$BIN" --exit-code 7
assert_contains child7_return_quit9 'exited with code 07'

# A signal stop is not a normal exit; continuing delivers SIGABRT to the child.
run_gdb sigabrt_default 0 -ex run -ex 'bt 3' -ex continue \
    --args "$BIN" --signal ABRT
assert_contains sigabrt_default 'Program received signal SIGABRT'
assert_contains sigabrt_default 'BEFORE_SIGNAL pid=.* sig=6'
assert_contains sigabrt_default 'Program terminated with signal SIGABRT'

run_gdb sigabrt_return 255 -return-child-result \
    -ex run -ex 'bt 3' -ex continue \
    --args "$BIN" --signal ABRT
assert_contains sigabrt_return 'Program terminated with signal SIGABRT'

run_gdb sigterm_return 255 -return-child-result \
    -ex run -ex continue \
    --args "$BIN" --signal TERM
assert_contains sigterm_return 'Program received signal SIGTERM'
assert_contains sigterm_return 'Program terminated with signal SIGTERM'

# -batch-silent hides GDB stdout, but command errors on stderr remain.
printf '\n===== SCENARIO silent_error_streams =====\n'
printf '$ gdb -q -nx -batch-silent -ex '\''printf "GDB_SILENT_MARKER\\n"'\'' -ex nosuch_batch_command_xyz\n'
gdb -q -nx -batch-silent \
    -ex 'printf "GDB_SILENT_MARKER\n"' \
    -ex 'nosuch_batch_command_xyz' \
    > "$SCEN/silent_error.stdout" 2> "$SCEN/silent_error.stderr"
silent_rc=$?
silent_stdout_bytes=$(wc -c < "$SCEN/silent_error.stdout" | tr -d '[:space:]')
printf '%s\n' "--- silent stdout begin (bytes=$silent_stdout_bytes) ---"
cat "$SCEN/silent_error.stdout"
printf '%s\n' '--- silent stdout end ---'
printf '%s\n' '--- silent stderr begin ---'
cat "$SCEN/silent_error.stderr"
printf '%s\n' '--- silent stderr end ---'
record_rc silent_error_streams 1 "$silent_rc"
if [[ "$silent_stdout_bytes" -eq 0 ]]; then
    pass silent_error_streams gdb_stdout_bytes=0
else
    fail silent_error_streams gdb_stdout_bytes=$silent_stdout_bytes expected=0
fi
if grep -Eq 'Undefined command: "nosuch_batch_command_xyz"' "$SCEN/silent_error.stderr"; then
    pass silent_error_streams error_visible_on_stderr
else
    fail silent_error_streams error_missing_on_stderr
fi

# Inferior output is not GDB stdout and remains visible.
run_gdb_silent_child() {
    local name="silent_child"
    printf '\n===== SCENARIO %s =====\n' "$name"
    printf '$ gdb -q -nx -batch-silent'
    printf ' %q' -ex 'printf "GDB_SILENT_MARKER\n"' -ex run --args "$BIN" --exit-code 0
    printf '\n'
    gdb -q -nx -batch-silent \
        -ex 'printf "GDB_SILENT_MARKER\n"' \
        -ex run --args "$BIN" --exit-code 0 \
        > "$SCEN/$name.out" 2>&1
    local rc=$?
    cat "$SCEN/$name.out"
    record_rc "$name" 0 "$rc"
}
run_gdb_silent_child
assert_contains silent_child 'CHILD_EXIT pid=.* code=0'
assert_not_contains silent_child 'GDB_SILENT_MARKER|Inferior 1|exited with code'

printf '\nALL_GDB_BATCH_ASSERTIONS checks=%d failures=%d\n' \
    "$CHECKS" "$FAILURES"
date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
if [[ "$FAILURES" -ne 0 ]]; then
    exit 1
fi
exit 0
