#!/usr/bin/env bash
# PB-010: QEMU 8.2.2 q35 guest ECAM config read + BAR0 MMIO read trace window.
# Direct kernel + initrd hook (no systemd/cloud-init): fast, deterministic boot.
# Correlates memory_region_ops_read / pci_cfg_read with the gpex host bridge source walk.
set -euo pipefail

echo "cmd=bash run.sh"
echo "started_utc=$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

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
    command -v "$tool" >/dev/null 2>&1 || { echo "Missing required tool: $tool" >&2; exit 2; }
done

mkdir -p "$RESULTS_DIR"
RESULTS_DIR=$(cd "$RESULTS_DIR" && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/pb010-qemu.XXXXXX")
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
    if [ "${KEEP_WORK:-0}" = "1" ]; then echo "Disposable files retained at $WORK"; else rm -rf "$WORK"; fi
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
    if [ -e /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then echo "accelerator=kvm"; else echo "accelerator=tcg"; fi
} > "$RESULTS_DIR/environment.txt"

qemu-img create -q -f qcow2 -F qcow2 -b "$GUEST_IMAGE" "$WORK/root-overlay.qcow2"
"$PYTHON_BIN" "$ROOT/make_initrd.py" \
    --source "$INITRD_IMAGE" \
    --collector "$ROOT/guest-collect.sh" \
    --hook "$ROOT/param.conf" \
    --output "$WORK/initrd-probe"

ACCEL=tcg
if [ -e /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then ACCEL=kvm; fi

DEVICE_ARGS=(-device edu,id=edu0)

{
    printf 'machine=q35,accel=%s\n' "$ACCEL"
    printf 'boot=direct kernel plus initrd with a root-ready param.conf collector hook; no systemd or cloud-init\n'
    printf '%s\n' "${DEVICE_ARGS[@]}"
    printf 'root_bus=00 (q35-pcihost + MCH; gpex.c walked as the generic host bridge reference)\n'
    printf 'edu: pci 0x1234:0x11e8, BAR0 1 MiB non-prefetchable MMIO\n'
    printf 'trace_window=QMP enables memory_region_ops_read,pci_cfg_read between PB010_TRACE_REQUEST and PB010_TRACE_END\n'
} > "$RESULTS_DIR/topology-args.txt"

RAW_LOG="$WORK/guest.raw.log"
GUEST_LOG="$RESULTS_DIR/guest.log"
BOOT_LOG="$RESULTS_DIR/boot.log"
TRACE_WORK="$WORK/rc-mmio.trace"
: > "$BOOT_LOG"
: > "$GUEST_LOG"
: > "$TRACE_WORK"
: > "$RESULTS_DIR/qmp-trace-control.txt"
: > "$RESULTS_DIR/exit-status.txt"

"$QEMU_BIN" \
    -name "pb010-rc-internals" \
    -machine "q35,accel=$ACCEL" \
    -cpu qemu64 \
    -smp 1 \
    -m 1024 \
    -display none \
    -no-reboot \
    -nic none \
    -kernel "$KERNEL_IMAGE" \
    -initrd "$WORK/initrd-probe" \
    -append 'root=LABEL=cloudimg-rootfs ro console=ttyS0 loglevel=4' \
    -drive "file=$WORK/root-overlay.qcow2,format=qcow2,if=virtio,cache=unsafe" \
    -serial "file:$BOOT_LOG" \
    -serial "file:$RAW_LOG" \
    -qmp "unix:$WORK/qmp.sock,server=on,wait=off" \
    -trace "file=$TRACE_WORK" \
    "${DEVICE_ARGS[@]}" &
QEMU_PID=$!

(
    sleep "$QEMU_TIMEOUT"
    kill -TERM "$QEMU_PID" 2>/dev/null || true
) &
WATCHDOG_PID=$!

marker_wait() {
    local marker="$1" limit=$(( $2 * 4 )) i=0
    while [ "$i" -lt "$limit" ]; do
        if grep -q "^${marker}" "$RAW_LOG" 2>/dev/null; then return 0; fi
        kill -0 "$QEMU_PID" 2>/dev/null || return 1
        sleep 0.25
        i=$((i + 1))
    done
    return 1
}

if marker_wait "PB010_TRACE_REQUEST" "$QEMU_TIMEOUT"; then
    "$PYTHON_BIN" "$ROOT/qmp_trace.py" "$WORK/qmp.sock" enable memory_region_ops_read pci_cfg_read \
        >> "$RESULTS_DIR/qmp-trace-control.txt" 2>&1 || true
else
    echo "PB010_TRACE_ERROR request marker not observed" >> "$RESULTS_DIR/qmp-trace-control.txt"
fi

if marker_wait "PB010_TRACE_END" "$QEMU_TIMEOUT"; then
    "$PYTHON_BIN" "$ROOT/qmp_trace.py" "$WORK/qmp.sock" disable memory_region_ops_read pci_cfg_read \
        >> "$RESULTS_DIR/qmp-trace-control.txt" 2>&1 || true
else
    echo "PB010_TRACE_ERROR end marker not observed" >> "$RESULTS_DIR/qmp-trace-control.txt"
fi

set +e
wait "$QEMU_PID"
QEMU_RC=$?
set -e
QEMU_PID=""
kill "$WATCHDOG_PID" 2>/dev/null || true
wait "$WATCHDOG_PID" 2>/dev/null || true
WATCHDOG_PID=""

tr -d '\r' < "$RAW_LOG" > "$WORK/guest.only.log"
cp "$WORK/guest.only.log" "$GUEST_LOG"
# Full trace is large because the window also captures HPET clock reads; keep it gzipped.
gzip -c "$TRACE_WORK" > "$RESULTS_DIR/qemu.trace.gz"

"$PYTHON_BIN" "$ROOT/decode_trace.py" "$GUEST_LOG" "$TRACE_WORK" > "$RESULTS_DIR/decoded-trace.txt"

{
    echo "\$ GUEST_IMAGE=/opt/guest/noble-server-cloudimg-amd64.img bash run.sh"
    cat "$GUEST_LOG"
    echo
    echo "===== QEMU trace window: memory_region_ops_read + pci_cfg_read ====="
    echo "trace_total_lines=$(wc -l < "$TRACE_WORK" | tr -d ' ')"
    cat "$RESULTS_DIR/decoded-trace.txt"
    echo
    echo "----- selected trace lines (pci_cfg_read + pci-conf-data + edu-mmio) -----"
    grep -E "^(pci_cfg_read |memory_region_ops_read .*name '(pci-conf-data|edu-mmio)')" "$TRACE_WORK" || true
} > "$RESULTS_DIR/run1.log"

echo "qemu_rc=$QEMU_RC" >> "$RESULTS_DIR/exit-status.txt"
if [ "$QEMU_RC" -ne 0 ]; then echo "QEMU exited with $QEMU_RC; see $BOOT_LOG" >&2; exit 1; fi
if ! grep -q 'PB010_GUEST_COLLECTION_END' "$GUEST_LOG"; then echo "Collection marker missing" >&2; exit 1; fi
if ! grep -q '^memory_region_ops_read ' "$TRACE_WORK"; then echo "No memory_region_ops_read trace lines captured" >&2; exit 1; fi
if ! grep -q '^pci_cfg_read ' "$TRACE_WORK"; then echo "No pci_cfg_read trace lines captured" >&2; exit 1; fi
echo "collection_marker=complete" >> "$RESULTS_DIR/exit-status.txt"

echo
echo "===== decoded correlation ====="
cat "$RESULTS_DIR/decoded-trace.txt"
echo "PB010_RUN_COMPLETE results=$RESULTS_DIR"
