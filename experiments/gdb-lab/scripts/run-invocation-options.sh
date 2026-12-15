#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
BUILD="$PWD/build"
BIN="$BUILD/invocation_options"
PROC_OUT="$BUILD/invocation-process.out"
NATIVE_PID=""

cleanup() {
    if [[ -n "$NATIVE_PID" ]]; then
        kill "$NATIVE_PID" 2>/dev/null || true
        wait "$NATIVE_PID" 2>/dev/null || true
    fi
}
trap cleanup EXIT

run() {
    printf '\n$'
    printf ' %q' "$@"
    printf '\n'
    "$@"
    local rc=$?
    printf '[exit=%d]\n' "$rc"
    return "$rc"
}

run_ok() {
    if ! run "$@"; then
        echo "UNEXPECTED_FAILURE command=$1"
        exit 1
    fi
}

record() {
    run "$@"
    return 0
}

run_capture() {
    local out="$1"
    shift
    printf '\n$'
    printf ' %q' "$@"
    printf '\n'
    "$@" 2>&1 | tee "$out"
    local rc=${PIPESTATUS[0]}
    printf '[exit=%d]\n' "$rc"
    return "$rc"
}

echo '$ bash scripts/run-invocation-options.sh'
date -u '+UTC_TIME=%Y-%m-%dT%H:%M:%SZ'
uname -m
run_ok cat /etc/os-release
run_ok gdb --version
run_ok gcc --version
run_ok ldd --version
rm -f "$BIN"
run_ok make invocation

echo
echo '===== 1. ordinary interactive startup versus -q ====='
printf '\n$'
printf '%s\n' " printf 'quit\\n' | gdb -nx"
printf 'quit\n' | gdb -nx
normal_rc=${PIPESTATUS[1]}
printf '[exit=%d]\n' "$normal_rc"
printf '\n$'
printf '%s\n' " printf 'quit\\n' | gdb -q -nx"
printf 'quit\n' | gdb -q -nx
quiet_rc=${PIPESTATUS[1]}
printf '[exit=%d]\n' "$quiet_rc"
if [[ "$normal_rc" -ne 0 || "$quiet_rc" -ne 0 ]]; then
    echo 'BANNER_STARTUP_FAILED'
    exit 1
fi

echo
echo '===== 2. -ex ordering ====='
run_ok gdb -q -nx -batch \
    -ex 'printf "EX_ONE\n"' \
    -ex 'printf "EX_TWO\n"' \
    -ex 'printf "EX_THREE\n"'

echo
echo '===== 3. -x and -ex ordering in both command-line orders ====='
run_ok gdb -q -nx -batch \
    -x scripts/invocation-options.gdb \
    -ex 'printf "EX_AFTER_X\n"'
run_ok gdb -q -nx -batch \
    -ex 'printf "EX_BEFORE_X\n"' \
    -x scripts/invocation-options.gdb

echo
echo '===== 4. --args preserves the complete inferior argument vector ====='
run_capture "$BUILD/args-complete.out" \
    gdb -q -nx -batch \
    -ex 'set pagination off' \
    -ex 'show args' \
    -ex 'run' \
    --args "$BIN" alpha 'two words' '$HOME' '*.c' '' \
    -ex 'printf "GDB_EX_MUST_NOT_RUN\n"'
args_rc=$?
if [[ "$args_rc" -ne 0 ]] || ! grep -Fq 'ARG[1]=<alpha>' "$BUILD/args-complete.out" || \
   ! grep -Fq 'ARG[2]=<two words>' "$BUILD/args-complete.out" || \
   ! grep -Fq 'ARG[3]=<$HOME>' "$BUILD/args-complete.out" || \
   ! grep -Fq 'ARG[4]=<*.c>' "$BUILD/args-complete.out" || \
   ! grep -Fq 'ARG[6]=<-ex>' "$BUILD/args-complete.out" || \
   ! grep -Fq 'ARG[7]=<printf "GDB_EX_MUST_NOT_RUN\n">' "$BUILD/args-complete.out"; then
    echo 'ARGS_VECTOR_CHECK_FAILED'
    exit 1
fi
if grep -Fq '^GDB_EX_MUST_NOT_RUN$' "$BUILD/args-complete.out"; then
    echo 'SWALLOWED_EX_WAS_EXECUTED_BY_GDB'
    exit 1
fi

echo
echo '===== negative A: -ex after --args is an inferior argument, and no run was requested ====='
run_capture "$BUILD/args-no-run.out" \
    gdb -q -nx -batch --args "$BIN" alpha \
    -ex 'printf "GDB_EX_MUST_NOT_RUN\n"'
no_run_rc=$?
if [[ "$no_run_rc" -ne 0 ]] || grep -Fq '^ARGC=' "$BUILD/args-no-run.out" || \
   grep -Fq '^GDB_EX_MUST_NOT_RUN$' "$BUILD/args-no-run.out"; then
    echo 'ARGS_NO_RUN_CHECK_FAILED'
    exit 1
fi
echo '[no inferior ARGC output and no GDB printf output, as expected for this invocation]'

echo
echo '===== 5. -batch exits automatically; distinguish command errors and inferior results ====='
run gdb -q -nx -batch -ex 'printf "BATCH_DONE\n"'
record gdb -q -nx -batch \
    -ex 'printf "BEFORE_COMMAND_ERROR\n"' \
    -ex 'definitely_not_a_gdb_command' \
    -ex 'printf "AFTER_COMMAND_ERROR\n"'
record gdb -q -nx -batch \
    -ex 'printf "BEFORE_LAST_ERROR\n"' \
    -ex 'definitely_not_a_gdb_command'

record gdb -q -nx -batch -ex 'run' \
    --args "$BIN" --exit-code 7
record gdb -q -nx -batch -return-child-result -ex 'run' \
    --args "$BIN" --exit-code 7
record gdb -q -nx -batch -ex 'run' -ex 'bt 3' \
    --args "$BIN" --abort

echo
echo '===== 6. --pid attach stops heartbeats; detach lets the process continue ====='
rm -f "$PROC_OUT" "$BUILD/stop-begin.count" "$BUILD/stop-end.count"
"$BIN" --idle 6 >"$PROC_OUT" 2>&1 &
NATIVE_PID=$!
ready=0
for _ in $(seq 1 50); do
    if grep -q '^READY' "$PROC_OUT" 2>/dev/null; then
        ready=1
        break
    fi
    if ! kill -0 "$NATIVE_PID" 2>/dev/null; then
        break
    fi
    sleep 0.1
done
if [[ "$ready" -ne 1 ]]; then
    echo 'INVOCATION_PROCESS_NOT_READY'
    cat "$PROC_OUT" || true
    exit 1
fi
cat "$PROC_OUT"
STOP_SHELL="b=\$(grep -c '^TICK' '$PROC_OUT' || true); printf '%s\\n' \"\$b\" > '$BUILD/stop-begin.count'; sleep 1; a=\$(grep -c '^TICK' '$PROC_OUT' || true); printf '%s\\n' \"\$a\" > '$BUILD/stop-end.count'; printf 'STOP_HEARTBEATS begin=%s end=%s\\n' \"\$b\" \"\$a\""
run_ok gdb -q -nx -batch "$BIN" -p "$NATIVE_PID" \
    -ex 'set pagination off' \
    -ex 'bt 4' \
    -ex "shell $STOP_SHELL" \
    -ex 'detach'
wait "$NATIVE_PID"
process_rc=$?
NATIVE_PID=""
cat "$PROC_OUT"
stop_begin=$(<"$BUILD/stop-begin.count")
stop_end=$(<"$BUILD/stop-end.count")
final_ticks=$(grep -c '^TICK' "$PROC_OUT" || true)
printf 'ATTACH_CHECK process_exit=%d stop_begin=%s stop_end=%s final_ticks=%s\n' \
    "$process_rc" "$stop_begin" "$stop_end" "$final_ticks"
if [[ "$process_rc" -ne 0 || "$stop_begin" != "$stop_end" || "$final_ticks" -le "$stop_end" ]]; then
    echo 'ATTACH_DETACH_CHECK_FAILED'
    exit 1
fi

echo
echo '===== negative B: --pid on a PID that has already exited ====='
"$BIN" --exit-code 0 >"$BUILD/dead-process.out" 2>&1 &
DEAD_PID=$!
wait "$DEAD_PID"
run_capture "$BUILD/dead-pid.out" \
    gdb -q -nx -batch "$BIN" --pid="$DEAD_PID"
dead_rc=$?
printf 'DEAD_PID_GDB_EXIT=%d\n' "$dead_rc"
if ! grep -Fq 'No such process' "$BUILD/dead-pid.out"; then
    echo 'DEAD_PID_ERROR_TEXT_NOT_FOUND'
    exit 1
fi
record gdb -q -nx -batch "$BIN" \
    -ex 'set pagination off' \
    --pid="$DEAD_PID"
echo '[the same dead PID is retried with a following successful -ex command]'
echo '[expected attach error text recorded; do not infer success from GDB exit code alone]'

echo
echo 'INVOCATION_OPTIONS_RESULTS banner=ok ex=ok x_ex_order=recorded args=ok batch=recorded pid=ok negative_controls=recorded'
