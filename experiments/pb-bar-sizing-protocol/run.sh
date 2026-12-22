#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
RESULTS_DIR=${RESULTS_DIR:-"$ROOT/results"}
GUEST_IMAGE=${GUEST_IMAGE:-/opt/guest/noble-server-cloudimg-amd64.img}
QEMU_TIMEOUT=${QEMU_TIMEOUT:-900}
QEMU_BIN=${QEMU_BIN:-qemu-system-x86_64}
PYTHON_BIN=${PYTHON_BIN:-python3}
KERNEL_IMAGE=${KERNEL_IMAGE:-$ROOT/.extract/vmlinuz}
INITRD_IMAGE=${INITRD_IMAGE:-$ROOT/.extract/initrd}

if [ ! -s "$GUEST_IMAGE" ]; then
    echo "Missing guest image: $GUEST_IMAGE" >&2
    echo "Set GUEST_IMAGE to a local Ubuntu noble amd64 qcow2 image." >&2
    exit 2
fi
GUEST_IMAGE=$(cd "$(dirname "$GUEST_IMAGE")" && pwd)/$(basename "$GUEST_IMAGE")
if [ ! -s "$KERNEL_IMAGE" ] || [ ! -s "$INITRD_IMAGE" ]; then
    echo "Missing extracted kernel or initrd in $ROOT/.extract" >&2
    echo "Run ./extract-kernel.sh, or set KERNEL_IMAGE and INITRD_IMAGE." >&2
    exit 2
fi
KERNEL_IMAGE=$(cd "$(dirname "$KERNEL_IMAGE")" && pwd)/$(basename "$KERNEL_IMAGE")
INITRD_IMAGE=$(cd "$(dirname "$INITRD_IMAGE")" && pwd)/$(basename "$INITRD_IMAGE")
for tool in "$QEMU_BIN" qemu-img sha256sum "$PYTHON_BIN"; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "Missing required tool: $tool" >&2
        exit 2
    }
done

mkdir -p "$RESULTS_DIR"
RESULTS_DIR=$(cd "$RESULTS_DIR" && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/pb066-qemu.XXXXXX")
QEMU_PID=""
WATCHDOG_PID=""
TRACE_PID=""
QMP_PORT=${QMP_PORT:-$("$PYTHON_BIN" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')}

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
    qemu-img --version | head -n 1
    echo "guest_image=$(basename "$GUEST_IMAGE")"
    echo "guest_sha256=$(sha256sum "$GUEST_IMAGE" | cut -d' ' -f1)"
    echo "kernel_sha256=$(sha256sum "$KERNEL_IMAGE" | cut -d' ' -f1)"
    echo "initrd_sha256=$(sha256sum "$INITRD_IMAGE" | cut -d' ' -f1)"
    echo "qemu_timeout_seconds=$QEMU_TIMEOUT"
    if [ -e /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
        echo "accelerator=kvm"
    else
        echo "accelerator=tcg"
    fi
} > "$RESULTS_DIR/environment.txt"

qemu-img create -q -f qcow2 -F qcow2 -b "$GUEST_IMAGE" "$WORK/overlay.qcow2"
qemu-img create -q -f raw "$WORK/nvme.img" 64M
"$PYTHON_BIN" "$ROOT/make_initrd.py" \
    --source "$INITRD_IMAGE" \
    --collector "$ROOT/guest-collect.sh" \
    --hook "$ROOT/param.conf" \
    --output "$WORK/initrd-probe"

ACCEL=tcg
if [ -e /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    ACCEL=kvm
fi

DEVICE_ARGS=(
    -device pcie-root-port,id=rp0,bus=pcie.0,addr=0x2,chassis=1,slot=1
    -device edu,bus=rp0,addr=0x0
    -device pcie-root-port,id=rp1,bus=pcie.0,addr=0x3,chassis=2,slot=2
    -drive "file=$WORK/nvme.img,format=raw,if=none,id=nvme0"
    -device nvme,bus=rp1,addr=0x0,drive=nvme0,serial=PB0660001
)

{
    printf 'machine=q35,accel=%s\n' "$ACCEL"
    printf 'boot=direct kernel plus initrd with a root-ready param.conf collector hook; no systemd or cloud-init\n'
    for arg in "${DEVICE_ARGS[@]}"; do
        printf '%s\n' "${arg//"$WORK"/WORK}"
    done
    printf 'trace_window=QMP enables pci_cfg_read,pci_cfg_write,pci_update_mappings_add,pci_update_mappings_del after PB066_TRACE_READY\n'
} > "$RESULTS_DIR/topology-args.txt"

: > "$RESULTS_DIR/boot.log"
: > "$RESULTS_DIR/guest.log"
: > "$RESULTS_DIR/config.trace"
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

set_trace_state() {
    local event=$1 state=$2
    qmp_command "{\"execute\":\"trace-event-set-state\",\"arguments\":{\"name\":\"$event\",\"enable\":$state}}" \
        >> "$RESULTS_DIR/trace-control.log"
}

run_trace_window() {
    local i event
    for ((i = 0; i < QEMU_TIMEOUT * 4; i++)); do
        if grep -q 'PB066_TRACE_READY' "$RESULTS_DIR/guest.log" 2>/dev/null; then
            break
        fi
        kill -0 "$QEMU_PID" 2>/dev/null || return 1
        sleep 0.25
    done
    grep -q 'PB066_TRACE_READY' "$RESULTS_DIR/guest.log" || return 1
    sleep 1
    for event in pci_cfg_read pci_cfg_write pci_update_mappings_add pci_update_mappings_del; do
        set_trace_state "$event" true || return 1
    done
    echo "trace_enabled=yes" >> "$RESULTS_DIR/trace-control.log"

    for ((i = 0; i < 480; i++)); do
        if grep -q 'PB066_PROBE_DONE' "$RESULTS_DIR/guest.log"; then
            break
        fi
        kill -0 "$QEMU_PID" 2>/dev/null || return 1
        sleep 0.25
    done
    grep -q 'PB066_PROBE_DONE' "$RESULTS_DIR/guest.log" || return 1
    sleep 1
    for event in pci_cfg_read pci_cfg_write pci_update_mappings_add pci_update_mappings_del; do
        set_trace_state "$event" false || return 1
    done
    echo "trace_disabled=yes" >> "$RESULTS_DIR/trace-control.log"
}

"$QEMU_BIN" \
    -name pb066-bar-sizing \
    -machine "q35,accel=$ACCEL" \
    -cpu qemu64 \
    -smp 1 \
    -m 1024 \
    -display none \
    -no-reboot \
    -nic none \
    -pidfile "$RESULTS_DIR/qemu.pid" \
    -kernel "$KERNEL_IMAGE" \
    -initrd "$WORK/initrd-probe" \
    -append 'root=LABEL=cloudimg-rootfs ro console=ttyS0 loglevel=4' \
    -drive "file=$WORK/overlay.qcow2,format=qcow2,if=virtio,cache=unsafe" \
    -serial "file:$RESULTS_DIR/boot.log" \
    -serial "file:$RESULTS_DIR/guest.log" \
    -qmp "tcp:127.0.0.1:$QMP_PORT,server=on,wait=off" \
    -trace "file=$RESULTS_DIR/config.trace" \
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
if ! grep -q 'PB066_GUEST_COLLECTION_END' "$RESULTS_DIR/guest.log"; then
    echo "Collection marker missing; see $RESULTS_DIR/guest.log" >&2
    echo "collection_marker=missing" >> "$RESULTS_DIR/exit-status.txt"
    exit 1
fi
if ! grep -q 'trace_enabled=yes' "$RESULTS_DIR/trace-control.log"; then
    echo "QMP did not enable configuration trace; see $RESULTS_DIR/trace-control.log" >&2
    exit 1
fi
if ! grep -q '^PROBE_RESTORED .* ok=yes' "$RESULTS_DIR/guest.log"; then
    echo "No BAR probe was restored successfully; see $RESULTS_DIR/guest.log" >&2
    exit 1
fi
if ! grep -q '^MMIO_after .* complement=yes' "$RESULTS_DIR/guest.log"; then
    echo "Post-restore edu MMIO check failed; see $RESULTS_DIR/guest.log" >&2
    exit 1
fi

"$PYTHON_BIN" "$ROOT/decode_bar.py" \
    --guest-log "$RESULTS_DIR/guest.log" \
    --output "$RESULTS_DIR/decoded-bars.txt"
echo "collection_marker=complete" >> "$RESULTS_DIR/exit-status.txt"
echo "Collection complete: $RESULTS_DIR/guest.log"
