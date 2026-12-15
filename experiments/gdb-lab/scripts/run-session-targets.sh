#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
BUILD="$PWD/build"
CORE="$BUILD/session-target.core"
QEMU_PID=""
NATIVE_PID=""

cleanup() {
    if [[ -n "$QEMU_PID" ]]; then
        kill "$QEMU_PID" 2>/dev/null || true
        wait "$QEMU_PID" 2>/dev/null || true
    fi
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

run_negative() {
    if run "$@"; then
        echo "UNEXPECTED_SUCCESS command=$1"
        exit 1
    else
        echo "[expected nonzero exit for negative control]"
    fi
}

run_negative_text() {
    local expected="$1"
    shift
    local out="$BUILD/negative-command.out"
    printf '\n$'
    printf ' %q' "$@"
    printf '\n'
    set +e
    "$@" 2>&1 | tee "$out"
    local rc=${PIPESTATUS[0]}
    set -e
    printf '[exit=%d]\n' "$rc"
    if ! grep -Fq "$expected" "$out"; then
        echo "NEGATIVE_TEXT_NOT_FOUND expected=$expected"
        exit 1
    fi
    echo "[expected error text recorded; exit code alone is not success evidence]"
}

echo '$ bash scripts/run-session-targets.sh'
date -u '+UTC_TIME=%Y-%m-%dT%H:%M:%SZ'
uname -m
run_ok gdb --version
run_ok gcc --version
run_ok gdb-multiarch --version
run_ok riscv64-unknown-elf-gcc --version
run_ok qemu-system-riscv64 --version
run_ok ldd --version

run_ok make clean
run_ok make all

echo
echo '===== 1. executable: load symbols, run, stop at a function ====='
run_ok gdb -q -batch ./build/session_target \
    -ex 'set pagination off' \
    -ex 'set confirm off' \
    -ex 'break examine_value' \
    -ex 'run --demo 37' \
    -ex 'print input' \
    -ex 'next' \
    -ex 'print derived' \
    -ex 'bt 3' \
    -ex 'kill'

echo
echo '===== 2. process: attach to a live PID, inspect, detach ====='
rm -f "$BUILD/process.out"
./build/session_target --idle 12 >"$BUILD/process.out" 2>&1 &
NATIVE_PID=$!
ready=0
for _ in $(seq 1 50); do
    if grep -q '^READY' "$BUILD/process.out" 2>/dev/null; then
        ready=1
        break
    fi
    if ! kill -0 "$NATIVE_PID" 2>/dev/null; then
        break
    fi
    sleep 0.1
done
if [[ "$ready" -ne 1 ]]; then
    echo 'PROCESS_NOT_READY'
    cat "$BUILD/process.out" || true
    exit 1
fi
cat "$BUILD/process.out"
run_ok gdb -q -batch ./build/session_target \
    -ex 'set pagination off' \
    -ex 'set confirm off' \
    -p "$NATIVE_PID" \
    -ex 'bt 5' \
    -ex 'print/x session_marker' \
    -ex 'detach' \
    -ex 'quit'
wait "$NATIVE_PID"
NATIVE_PID=""

echo
echo '===== 3. core: generate a snapshot, then inspect it offline ====='
rm -f "$CORE"
run_ok gdb -q -batch ./build/session_target \
    -ex 'set pagination off' \
    -ex 'set confirm off' \
    -ex 'run --crash' \
    -ex 'bt 4' \
    -ex "generate-core-file $CORE" \
    -ex 'kill'
if [[ ! -s "$CORE" ]]; then
    echo "CORE_NOT_CREATED $CORE"
    exit 1
fi
ls -lh "$CORE"
run_ok gdb -q -batch ./build/session_target "$CORE" \
    -ex 'set pagination off' \
    -ex 'bt 5' \
    -ex 'print/x session_marker' \
    -ex 'print crash_local'

echo
echo '===== 4. remote: QEMU RISC-V gdbstub, symbols from local ELF ====='
rm -f "$BUILD/qemu.log"
qemu-system-riscv64 \
    -machine virt -m 128M -bios none \
    -kernel ./build/remote_target.elf \
    -display none -serial none -monitor none \
    -S -gdb tcp:127.0.0.1:2345 \
    >"$BUILD/qemu.log" 2>&1 &
QEMU_PID=$!
sleep 1
if ! kill -0 "$QEMU_PID" 2>/dev/null; then
    echo 'QEMU_FAILED_TO_START'
    cat "$BUILD/qemu.log" || true
    exit 1
fi
run_ok gdb-multiarch -q -batch ./build/remote_target.elf \
    -ex 'set pagination off' \
    -ex 'set confirm off' \
    -ex 'target remote 127.0.0.1:2345' \
    -ex 'break remote_loop' \
    -ex 'continue' \
    -ex 'print remote_answer' \
    -ex 'bt 2' \
    -ex 'detach' \
    -ex 'quit'
kill "$QEMU_PID" 2>/dev/null || true
wait "$QEMU_PID" 2>/dev/null || true
QEMU_PID=""

echo
echo '===== negative A: run without an executable ====='
run_negative gdb -q -batch -ex 'set confirm off' -ex 'run'

echo
echo '===== negative B: a core snapshot has no live execution stream ====='
run_negative gdb -q -batch ./build/session_target "$CORE" \
    -ex 'set pagination off' \
    -ex 'continue'

echo
echo '===== negative C: no remote listener at the requested address ====='
run_negative gdb-multiarch -q -batch \
    -ex 'target remote 127.0.0.1:1'

echo
echo '===== negative D: attach to a PID that has already exited ====='
./build/session_target --demo 0 >"$BUILD/dead-process.out" 2>&1 &
DEAD_PID=$!
wait "$DEAD_PID"
run_negative_text 'ptrace: No such process.' \
    gdb -q -batch ./build/session_target \
    -ex 'set pagination off' \
    --pid="$DEAD_PID"

echo
echo 'SESSION_TARGET_RESULTS executable=ok process=ok core=ok remote=ok negative_controls=recorded'
