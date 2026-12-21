#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/logging-history"
SCEN="$CTX/scenarios"
BIN="$CTX/logging_probe"
EXPECTED_CFLAGS="-g -O0 -Wall -Wextra -fno-omit-frame-pointer"
export CC="${CC:-gcc}"
export DEBUGINFOD_URLS=

printf '$ bash scripts/run-gdb-logging-history.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release
printf 'EXPECTED_CFLAGS=%s\n' "$EXPECTED_CFLAGS"

rm -rf "$CTX"
mkdir -p "$SCEN"
"$CC" $EXPECTED_CFLAGS -o "$BIN" src/logging_probe.c || exit 1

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

assert_contains() {
    local name="$1"
    local pattern="$2"
    local file="$SCEN/$name.out"
    if grep -Eq -- "$pattern" "$file"; then
        pass "$name contains=$pattern"
    else
        fail "$name missing_regex=$pattern"
    fi
}

assert_not_contains() {
    local name="$1"
    local pattern="$2"
    local file="$SCEN/$name.out"
    if grep -Eq -- "$pattern" "$file"; then
        fail "$name unexpected_regex=$pattern"
    else
        pass "$name absent=$pattern"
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
    printf '[gdb_exit=%d]\n' "$rc"
    if [[ "$rc" -eq "$expected_rc" ]]; then
        pass "$name exit=$rc expected=$expected_rc"
    else
        fail "$name exit expected=$expected_rc actual=$rc"
    fi
}

run_pty() {
    local name="$1"
    shift

    printf '\n===== SCENARIO %s =====\n' "$name"
    printf '$ python3 -u scripts/gdb_pty_probe.py %s\n' "$*"
    python3 -u scripts/gdb_pty_probe.py "$@" > "$SCEN/$name.out" 2>&1
    local rc=$?
    cat "$SCEN/$name.out"
    printf '[pty_driver_exit=%d]\n' "$rc"
    if [[ "$rc" -eq 0 ]]; then
        pass "$name pty_driver_exit=0"
    else
        fail "$name pty_driver_exit=$rc"
    fi
}

# redirect on: GDB output goes only to the log; inferior output still reaches
# the terminal. trace-commands adds the following command text with a '+' prefix.
LOG="$SCEN/redirect-on.log"
run_gdb redirect_on 0 "$BIN" \
    -ex 'set debuginfod enabled off' \
    -ex "set logging file $LOG" \
    -ex 'set logging overwrite on' \
    -ex 'set logging redirect on' \
    -ex 'set logging enabled on' \
    -ex 'set trace-commands on' \
    -ex 'printf "GDB_REDIRECT_MARKER\n"' \
    -ex 'run' \
    -ex 'printf "AFTER_RUN_MARKER\n"' \
    -ex 'set logging enabled off'
assert_contains redirect_on 'INFERIOR_BEGIN|INFERIOR_END'
assert_not_contains redirect_on 'GDB_REDIRECT_MARKER'
if grep -q 'GDB_REDIRECT_MARKER' "$LOG"; then
    pass 'redirect_on log contains GDB marker'
else
    fail 'redirect_on log missing GDB marker'
fi
if grep -Eq '^\+printf "GDB_REDIRECT_MARKER' "$LOG" && grep -q '^+run' "$LOG"; then
    pass 'trace-commands writes +printf and +run into log'
else
    fail 'trace-commands missing traced command text in log'
fi
if grep -q 'INFERIOR_BEGIN' "$LOG"; then
    fail 'redirect_on log unexpectedly contains inferior output'
else
    pass 'redirect_on log excludes inferior stdout'
fi
if grep -q 'AFTER_RUN_MARKER' "$LOG"; then
    pass 'redirect_on log contains post-run GDB output'
else
    fail 'redirect_on log missing post-run GDB output'
fi
printf '%s\n' '--- redirect-on.log begin ---'
cat "$LOG"
printf '%s\n' '--- redirect-on.log end ---'

# redirect off: same GDB output appears on terminal and in the log. Commands
# from -ex are not echoed by default.
LOG="$SCEN/redirect-off.log"
run_gdb redirect_off 0 "$BIN" \
    -ex 'set debuginfod enabled off' \
    -ex "set logging file $LOG" \
    -ex 'set logging overwrite on' \
    -ex 'set logging redirect off' \
    -ex 'set logging enabled on' \
    -ex 'show logging' \
    -ex 'printf "GDB_BOTH_MARKER\n"' \
    -ex 'run' \
    -ex 'set logging enabled off'
assert_contains redirect_off 'GDB_BOTH_MARKER'
assert_contains redirect_off 'INFERIOR_BEGIN'
assert_not_contains redirect_off '\+printf "GDB_BOTH_MARKER'
if grep -q 'GDB_BOTH_MARKER' "$LOG"; then
    pass 'redirect_off log contains GDB marker'
else
    fail 'redirect_off log missing GDB marker'
fi
if grep -q 'INFERIOR_BEGIN' "$LOG"; then
    fail 'redirect_off log unexpectedly contains inferior output'
else
    pass 'redirect_off log excludes inferior stdout'
fi
if grep -q 'logging redirect:  off' "$LOG"; then
    pass 'redirect_off records show logging state'
else
    fail 'redirect_off log missing show logging state'
fi
printf 'LOG_MODE '
stat -c '%a %n' "$LOG"
if [[ "$(stat -c '%a' "$LOG")" == "644" ]]; then
    pass 'new logging file mode=644 under umask 022'
else
    fail 'unexpected logging file mode'
fi

# A real interactive PTY also logs output but not the readline-echoed command
# text by default. The command is visible in the terminal transcript only.
PTY_LOG="$SCEN/pty-logging.log"
printf '\n===== SCENARIO pty_logging =====\n'
printf '$ GDB019_LOG=%s python3 -u scripts/gdb_pty_probe.py pty-logging\n' "$PTY_LOG"
GDB019_LOG="$PTY_LOG" python3 -u scripts/gdb_pty_probe.py pty-logging "$BIN" \
    > "$SCEN/pty_logging.out" 2>&1
rc=$?
cat "$SCEN/pty_logging.out"
printf '[pty_driver_exit=%d]\n' "$rc"
if [[ "$rc" -eq 0 ]]; then pass 'pty logging driver exit=0'; else fail 'pty logging driver failed'; fi
assert_contains pty_logging 'PTY_LOGGED_OUTPUT'
if grep -q 'PTY_LOGGED_OUTPUT' "$PTY_LOG"; then
    pass 'interactive log contains GDB output marker'
else
    fail 'interactive log missing output marker'
fi
if grep -q 'printf "PTY_LOGGED_OUTPUT' "$PTY_LOG"; then
    fail 'interactive log unexpectedly contains typed command text'
else
    pass 'interactive log excludes readline-echoed command text'
fi
printf '%s\n' '--- pty-logging.log begin ---'
cat "$PTY_LOG"
printf '%s\n' '--- pty-logging.log end ---'

# Append versus overwrite, starting from a known sentinel.
printf 'OLD_SENTINEL_APPEND\n' > "$SCEN/append.log"
run_gdb append_log 0 "$BIN" \
    -ex "set logging file $SCEN/append.log" \
    -ex 'set logging overwrite off' \
    -ex 'set logging enabled on' \
    -ex 'printf "NEW_APPEND_MARKER\n"' \
    -ex 'set logging enabled off'
if grep -q 'OLD_SENTINEL_APPEND' "$SCEN/append.log" \
   && grep -q 'NEW_APPEND_MARKER' "$SCEN/append.log"; then
    pass 'append preserves old sentinel and adds new output'
else
    fail 'append did not preserve both old and new content'
fi

printf 'OLD_SENTINEL_OVERWRITE\n' > "$SCEN/overwrite.log"
run_gdb overwrite_log 0 "$BIN" \
    -ex "set logging file $SCEN/overwrite.log" \
    -ex 'set logging overwrite on' \
    -ex 'set logging enabled on' \
    -ex 'printf "NEW_OVERWRITE_MARKER\n"' \
    -ex 'set logging enabled off'
if grep -q 'OLD_SENTINEL_OVERWRITE' "$SCEN/overwrite.log"; then
    fail 'overwrite preserved old sentinel'
else
    pass 'overwrite removes old sentinel'
fi
if grep -q 'NEW_OVERWRITE_MARKER' "$SCEN/overwrite.log"; then
    pass 'overwrite writes new output'
else
    fail 'overwrite missing new output'
fi

# A missing parent directory makes file selection fail, while the later
# enabled state can still look deceptively positive.
BAD_LOG="$SCEN/no-such-dir-019/session.log"
rm -rf "$SCEN/no-such-dir-019"
run_gdb bad_log_path 0 "$BIN" \
    -ex "set logging file $BAD_LOG" \
    -ex 'set logging enabled on' \
    -ex 'show logging' \
    -ex 'printf "AFTER_BAD_PATH\n"'
assert_contains bad_log_path 'No such file or directory'
assert_contains bad_log_path 'logging enabled:  on'
if [[ -e "$BAD_LOG" ]]; then
    fail 'bad logging path unexpectedly created a file'
else
    pass 'bad logging path leaves file absent despite enabled=on'
fi

# Batch does not expose or save readline history, even when save is explicitly on.
printf 'OLD_HISTORY_ONE\nOLD_HISTORY_TWO\n' > "$SCEN/batch.hist"
cp "$SCEN/batch.hist" "$SCEN/batch.hist.before"
printf '\n===== SCENARIO batch_history =====\n'
printf '$ GDBHISTFILE=%s gdb -q -nx -batch ...\n' "$SCEN/batch.hist"
GDBHISTFILE="$SCEN/batch.hist" gdb -q -nx -batch "$BIN" \
    -ex 'set debuginfod enabled off' \
    -ex 'show commands' \
    -ex 'set history save on' \
    -ex 'set history size 20' \
    -ex 'printf "BATCH_HISTORY_MARKER\n"' > "$SCEN/batch_history.out" 2>&1
rc=$?
cat "$SCEN/batch_history.out"
printf '[gdb_exit=%d]\n' "$rc"
assert_contains batch_history 'BATCH_HISTORY_MARKER'
assert_not_contains batch_history 'OLD_HISTORY_ONE'
if cmp -s "$SCEN/batch.hist" "$SCEN/batch.hist.before"; then
    pass 'batch history file unchanged after save-on session'
else
    fail 'batch history file changed unexpectedly'
fi
if grep -q 'BATCH_HISTORY_MARKER' "$SCEN/batch.hist"; then
    fail 'batch wrote -ex command marker into history'
else
    pass 'batch did not write -ex commands into history file'
fi

# Redirected stdin is not a PTY: old history is visible, but this run's commands
# are not appended on exit in the tested GDB build.
printf 'OLD_HISTORY_ONE\nOLD_HISTORY_TWO\n' > "$SCEN/pipe.hist"
printf '\n===== SCENARIO pipe_history =====\n'
printf '$ printf commands | GDBHISTFILE=%s gdb -q -nx ...\n' "$SCEN/pipe.hist"
printf '%s\n' \
    'show commands' \
    'set history save on' \
    'set history size 20' \
    'printf "PIPE_HISTORY_MARKER\n"' \
    'quit' \
    | GDBHISTFILE="$SCEN/pipe.hist" gdb -q -nx "$BIN" > "$SCEN/pipe_history.out" 2>&1
rc=$?
cat "$SCEN/pipe_history.out"
printf '[gdb_exit=%d]\n' "$rc"
assert_contains pipe_history 'OLD_HISTORY_ONE'
if grep -q 'PIPE_HISTORY_MARKER' "$SCEN/pipe.hist"; then
    fail 'redirected-stdin session unexpectedly appended command marker'
else
    pass 'redirected-stdin session did not append new command to history file'
fi

# Real interactive PTY: old history loads, new commands are saved, and a new
# history file is created with owner-only permissions.
printf 'OLD_HISTORY_ONE\nOLD_HISTORY_TWO\n' > "$SCEN/pty-load.hist"
chmod 600 "$SCEN/pty-load.hist"
printf '\n===== SCENARIO pty_history_load =====\n'
printf '$ GDBHISTFILE=%s python3 -u scripts/gdb_pty_probe.py history-load\n' "$SCEN/pty-load.hist"
GDBHISTFILE="$SCEN/pty-load.hist" python3 -u scripts/gdb_pty_probe.py history-load "$BIN" \
    > "$SCEN/pty_history_load.out" 2>&1
rc=$?
cat "$SCEN/pty_history_load.out"
printf '[pty_driver_exit=%d]\n' "$rc"
if [[ "$rc" -eq 0 ]]; then pass 'pty history-load driver exit=0'; else fail 'pty history-load driver failed'; fi
assert_contains pty_history_load 'OLD_HISTORY_ONE'
assert_contains pty_history_load 'history save.*off|Saving of the history record on exit is off'
if grep -q 'set environment DEMO_HISTORY_VALUE' "$SCEN/pty-load.hist" \
   && grep -q 'HISTORY_ALPHA' "$SCEN/pty-load.hist"; then
    pass 'interactive history saves commands and environment assignment'
else
    fail 'interactive history missing new commands'
fi
if grep -q 'OLD_HISTORY_ONE' "$SCEN/pty-load.hist"; then
    pass 'interactive history retains old entries with size 20'
else
    fail 'interactive history lost old entries'
fi
printf '%s\n' '--- pty-load.hist begin ---'
nl -ba "$SCEN/pty-load.hist"
printf '%s\n' '--- pty-load.hist end ---'

rm -f "$SCEN/pty-size.hist"
printf '\n===== SCENARIO pty_history_size =====\n'
printf '$ GDBHISTFILE=%s python3 -u scripts/gdb_pty_probe.py history-size\n' "$SCEN/pty-size.hist"
GDBHISTFILE="$SCEN/pty-size.hist" python3 -u scripts/gdb_pty_probe.py history-size "$BIN" \
    > "$SCEN/pty_history_size.out" 2>&1
rc=$?
cat "$SCEN/pty_history_size.out"
printf '[pty_driver_exit=%d]\n' "$rc"
if [[ "$rc" -eq 0 ]]; then pass 'pty history-size driver exit=0'; else fail 'pty history-size driver failed'; fi
HIST_LINES=()
mapfile -t HIST_LINES < "$SCEN/pty-size.hist"
printf 'HISTORY_LINE_COUNT=%d\n' "${#HIST_LINES[@]}"
nl -ba "$SCEN/pty-size.hist"
if [[ "${#HIST_LINES[@]}" -eq 3 ]]; then
    pass 'history size=3 leaves exactly 3 saved entries'
else
    fail "history size expected 3 actual ${#HIST_LINES[@]}"
fi
if grep -q 'HIST_D' "$SCEN/pty-size.hist" && ! grep -q 'HIST_A' "$SCEN/pty-size.hist"; then
    pass 'history size keeps newest entries and drops older ones'
else
    fail 'history size did not keep newest entries'
fi
hist_mode=$(stat -c '%a' "$SCEN/pty-size.hist")
printf 'HISTORY_FILE_MODE=%s\n' "$hist_mode"
if [[ "$hist_mode" == "600" ]]; then
    pass 'new history file mode=600'
else
    fail "unexpected history file mode=$hist_mode"
fi

# Batch output does not hit a pager even with pagination explicitly enabled.
run_gdb batch_pagination 0 "$BIN" \
    -ex 'set debuginfod enabled off' \
    -ex 'set pagination on' \
    -ex 'set height 6' \
    -ex 'break logging_observe' \
    -ex 'run' \
    -ex 'x/24gx page_data'
assert_not_contains batch_pagination '--Type <RET> for more'
assert_contains batch_pagination '1917'

# A real PTY demonstrates the pager prompt, q, pagination off, and height 0.
run_pty pty_pagination pagination "$BIN"
assert_contains pty_pagination '--Type <RET> for more'
assert_contains pty_pagination 'PAGER_DETECTED send=q'
assert_contains pty_pagination 'pagination is off|State of GDB output pagination is off'
assert_contains pty_pagination '1907'
assert_contains pty_pagination 'Number of lines gdb thinks are in a page is unlimited'

# The recommended unattended recipe: redirect off plus outer terminal capture
# preserves both GDB output and inferior output, while trace-commands records
# the commands that produced the GDB log.
RECIPE_LOG="$SCEN/recommended-gdb.log"
run_gdb recommended_recipe 0 "$BIN" \
    -ex 'set debuginfod enabled off' \
    -ex "set logging file $RECIPE_LOG" \
    -ex 'set logging overwrite on' \
    -ex 'set logging redirect off' \
    -ex 'set logging enabled on' \
    -ex 'set trace-commands on' \
    -ex 'set pagination off' \
    -ex 'break logging_observe' \
    -ex 'run' \
    -ex 'x/8gx page_data' \
    -ex 'continue' \
    -ex 'set logging enabled off'
assert_contains recommended_recipe 'Breakpoint 1, logging_observe'
assert_contains recommended_recipe 'INFERIOR_BEGIN'
assert_contains recommended_recipe 'OBSERVE iteration=1 marker='
assert_contains recommended_recipe 'INFERIOR_END'
if grep -q '^+x/8gx page_data' "$RECIPE_LOG"; then
    pass 'recommended recipe traces x/8gx into gdb.log'
else
    fail 'recommended recipe missing traced x command'
fi

printf '\nHISTORY_AND_LOGGING_FILES\n'
find "$SCEN" -maxdepth 1 -type f \
    \( -name '*.log' -o -name '*.hist' \) \
    -printf '%m %s %f\n' | sort

printf '\nALL_GDB_LOGGING_HISTORY_ASSERTIONS checks=%d failures=%d\n' "$CHECKS" "$FAILURES"
if [[ "$FAILURES" -ne 0 ]]; then
    exit 1
fi
exit 0
