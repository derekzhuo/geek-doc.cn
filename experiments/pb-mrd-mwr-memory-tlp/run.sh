#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
RESULTS_DIR=${RESULTS_DIR:-"$ROOT/results"}
KERNEL_IMAGE=${KERNEL_IMAGE:-"$ROOT/.extract/vmlinuz"}
GUEST_IMAGE=${GUEST_IMAGE:-/opt/guest/noble-server-cloudimg-amd64.img}
QEMU_TIMEOUT=${QEMU_TIMEOUT:-300}
QEMU_BIN=${QEMU_BIN:-qemu-system-x86_64}
QMP_PORT=${QMP_PORT:-4444}
PYTHON_BIN=${PYTHON_BIN:-python3}

if [ ! -s "$KERNEL_IMAGE" ]; then
    echo "Missing kernel image: $KERNEL_IMAGE" >&2
    echo "Extract /vmlinuz-*-generic from an Ubuntu noble cloud image or set KERNEL_IMAGE." >&2
    exit 2
fi
KERNEL_IMAGE=$(cd "$(dirname "$KERNEL_IMAGE")" && pwd)/$(basename "$KERNEL_IMAGE")
if ! command -v "$PYTHON_BIN" >/dev/null 2>&1 && [ -x /opt/venvs/cocotb/bin/python3 ]; then
    PYTHON_BIN=/opt/venvs/cocotb/bin/python3
fi
for tool in "$QEMU_BIN" gcc sha256sum; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "Missing required tool: $tool" >&2
        exit 2
    }
done
"$PYTHON_BIN" --version >/dev/null 2>&1 || {
    echo "Missing Python 3; set PYTHON_BIN." >&2
    exit 2
}

mkdir -p "$RESULTS_DIR"
RESULTS_DIR=$(cd "$RESULTS_DIR" && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/pb018-qemu.XXXXXX")
QEMU_PID=""
WATCHDOG_PID=""
TRACE_PID=""

cleanup() {
    local rc=$?
    if [ -n "$TRACE_PID" ]; then
        kill "$TRACE_PID" 2>/dev/null || true
        wait "$TRACE_PID" 2>/dev/null || true
    fi
    if [ -n "$WATCHDOG_PID" ]; then
        kill "$WATCHDOG_PID" 2>/dev/null || true
        wait "$WATCHDOG_PID" 2>/dev/null || true
    fi
    if [ -n "$QEMU_PID" ] && kill -0 "$QEMU_PID" 2>/dev/null; then
        kill -TERM "$QEMU_PID" 2>/dev/null || true
        wait "$QEMU_PID" 2>/dev/null || true
    fi
    rm -f "$RESULTS_DIR/qemu.pid"
    if [ "${KEEP_WORK:-0}" = "1" ]; then
        echo "Disposable files retained at $WORK"
    else
        rm -rf "$WORK"
    fi
    exit "$rc"
}
trap cleanup EXIT INT TERM

{
    echo "date_utc=$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "host_kernel=$(uname -srm)"
    "$QEMU_BIN" --version | head -n 1
    if command -v qemu-img >/dev/null 2>&1; then
        qemu-img --version | head -n 1
    fi
    echo "kernel_image=$(basename "$KERNEL_IMAGE")"
    echo "kernel_sha256=$(sha256sum "$KERNEL_IMAGE" | cut -d' ' -f1)"
    if [ -s "$GUEST_IMAGE" ]; then
        echo "source_guest_image=$(basename "$GUEST_IMAGE")"
        echo "source_guest_sha256=$(sha256sum "$GUEST_IMAGE" | cut -d' ' -f1)"
    fi
    echo "qemu_timeout_seconds=$QEMU_TIMEOUT"
    if [ -e /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
        echo "accelerator=kvm"
    else
        echo "accelerator=tcg"
    fi
} > "$RESULTS_DIR/environment.txt"

"$QEMU_BIN" -trace help > "$WORK/qemu-trace-events.txt"
trace_event_count=$(wc -l < "$WORK/qemu-trace-events.txt" | tr -d ' ')
echo "trace_event_count=$trace_event_count" >> "$RESULTS_DIR/environment.txt"
grep -E 'memory_region_ops_(read|write)' "$WORK/qemu-trace-events.txt" \
    > "$RESULTS_DIR/memory-region-events.txt" || true
grep -Ei 'tlp|mrd|mwr|cpld|completion' "$WORK/qemu-trace-events.txt" \
    > "$RESULTS_DIR/tlp-keyword-events.txt" || true

gcc -static -O2 -Wall -Wextra -o "$WORK/guest_init" "$ROOT/guest_init.c"
"$PYTHON_BIN" "$ROOT/make_initramfs.py" "$WORK/guest_init" "$WORK/initramfs.cpio.gz"

ACCEL=tcg
if [ -e /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    ACCEL=kvm
fi

DEVICE_ARGS=(
    -device pcie-root-port,id=rp0,bus=pcie.0,addr=0x2,chassis=1,slot=1
    -device edu,bus=rp0,addr=0x0
)

{
    printf 'machine=q35,accel=%s\n' "$ACCEL"
    printf 'boot=direct Linux kernel + minimal initramfs; no root disk and no cloud-init\n'
    printf 'kernel_cmdline=console=ttyS0 loglevel=4\n'
    printf '%s\n' "${DEVICE_ARGS[@]}"
    printf 'trace_events=memory_region_ops_read,memory_region_ops_write (enabled via QMP before probe, disabled after probe)\n'
} > "$RESULTS_DIR/topology-args.txt"

: > "$RESULTS_DIR/boot.log"
: > "$RESULTS_DIR/guest.log"
: > "$RESULTS_DIR/memory-region.trace"
: > "$RESULTS_DIR/trace-control.log"
: > "$RESULTS_DIR/exit-status.txt"

qmp_command() {
    local payload=$1 greeting response
    exec 3<>"/dev/tcp/127.0.0.1/$QMP_PORT" || return 1
    IFS= read -r -u3 greeting || { exec 3<&-; return 1; }
    printf '%s\n' '{"execute":"qmp_capabilities"}' >&3
    IFS= read -r -u3 response || { exec 3<&- 3>&-; return 1; }
    printf '%s\n' "$payload" >&3
    IFS= read -r -u3 response || { exec 3<&- 3>&-; return 1; }
    exec 3<&- 3>&-
    printf '%s\n' "$response"
    case "$response" in
        *'"return"'*) return 0 ;;
        *) return 1 ;;
    esac
}

run_trace_window() {
    local i
    for ((i = 0; i < 1200; i++)); do
        if grep -q 'PB018_TRACE_READY' "$RESULTS_DIR/guest.log"; then
            break
        fi
        kill -0 "$QEMU_PID" 2>/dev/null || return 1
        sleep 0.25
    done
    grep -q 'PB018_TRACE_READY' "$RESULTS_DIR/guest.log" || return 1
    sleep 0.5
    qmp_command '{"execute":"trace-event-set-state","arguments":{"name":"memory_region_ops_read","enable":true}}' >> "$RESULTS_DIR/trace-control.log" || return 1
    qmp_command '{"execute":"trace-event-set-state","arguments":{"name":"memory_region_ops_write","enable":true}}' >> "$RESULTS_DIR/trace-control.log" || return 1
    echo "trace_enabled=yes" >> "$RESULTS_DIR/trace-control.log"

    for ((i = 0; i < 120; i++)); do
        if grep -q 'PB018_PROBE_DONE' "$RESULTS_DIR/guest.log"; then
            break
        fi
        sleep 0.25
    done
    qmp_command '{"execute":"trace-event-set-state","arguments":{"name":"memory_region_ops_read","enable":false}}' >> "$RESULTS_DIR/trace-control.log" || return 1
    qmp_command '{"execute":"trace-event-set-state","arguments":{"name":"memory_region_ops_write","enable":false}}' >> "$RESULTS_DIR/trace-control.log" || return 1
    echo "trace_disabled=yes" >> "$RESULTS_DIR/trace-control.log"
}

"$QEMU_BIN" \
    -name pb018-memory-tlp \
    -machine "q35,accel=$ACCEL" \
    -cpu max \
    -smp 2 \
    -m 1024 \
    -display none \
    -no-reboot \
    -nic none \
    -pidfile "$RESULTS_DIR/qemu.pid" \
    -kernel "$KERNEL_IMAGE" \
    -initrd "$WORK/initramfs.cpio.gz" \
    -append 'console=ttyS0 loglevel=4' \
    -serial "file:$RESULTS_DIR/boot.log" \
    -serial "file:$RESULTS_DIR/guest.log" \
    -qmp "tcp:127.0.0.1:$QMP_PORT,server=on,wait=off" \
    -trace "file=$RESULTS_DIR/memory-region.trace" \
    "${DEVICE_ARGS[@]}" &
QEMU_PID=$!

run_trace_window &
TRACE_PID=$!

(
    sleep "$QEMU_TIMEOUT"
    kill -TERM "$QEMU_PID" 2>/dev/null || true
) &
WATCHDOG_PID=$!

set +e
wait "$QEMU_PID"
QEMU_RC=$?
set -e
QEMU_PID=""
kill "$WATCHDOG_PID" 2>/dev/null || true
wait "$WATCHDOG_PID" 2>/dev/null || true
WATCHDOG_PID=""
if [ -n "$TRACE_PID" ]; then
    wait "$TRACE_PID" 2>/dev/null || true
    TRACE_PID=""
fi

echo "qemu_rc=$QEMU_RC" >> "$RESULTS_DIR/exit-status.txt"
if [ "$QEMU_RC" -ne 0 ]; then
    echo "QEMU exited with $QEMU_RC; see $RESULTS_DIR/boot.log" >&2
    exit 1
fi
if ! grep -q 'PB018_GUEST_COLLECTION_END' "$RESULTS_DIR/guest.log"; then
    echo "Collection marker missing; see $RESULTS_DIR/guest.log" >&2
    echo "collection_marker=missing" >> "$RESULTS_DIR/exit-status.txt"
    exit 1
fi
if ! grep -q 'mmio_probe_rc=0' "$RESULTS_DIR/guest.log"; then
    echo "MMIO probe did not complete successfully; see $RESULTS_DIR/guest.log" >&2
    exit 1
fi
if ! grep -q 'trace_enabled=yes' "$RESULTS_DIR/trace-control.log"; then
    echo "QMP did not enable memory-region tracing; see $RESULTS_DIR/trace-control.log" >&2
    exit 1
fi
if ! grep -q "name 'edu-mmio'" "$RESULTS_DIR/memory-region.trace"; then
    echo "No edu-mmio events captured; see $RESULTS_DIR/memory-region.trace" >&2
    exit 1
fi
grep "name 'edu-mmio'" "$RESULTS_DIR/memory-region.trace" > "$RESULTS_DIR/edu-mmio.trace"
awk '{print $1, "addr=" $7, "value=" $9, "size=" $11}' \
    "$RESULTS_DIR/edu-mmio.trace" > "$RESULTS_DIR/mmio-events.txt"
echo "collection_marker=complete" >> "$RESULTS_DIR/exit-status.txt"
echo "Collection complete: $RESULTS_DIR/guest.log"
