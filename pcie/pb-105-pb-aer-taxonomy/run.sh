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
WORK=$(mktemp -d "${TMPDIR:-/tmp}/pb105-qemu.XXXXXX")
QEMU_PID=""
WATCHDOG_PID=""

cleanup() {
    local rc=$?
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
    if command -v dpkg-query >/dev/null 2>&1; then
        echo "linux_libc_dev=$(dpkg-query -W -f='${Version}' linux-libc-dev 2>/dev/null || echo unknown)"
        echo "pciutils_version=$(dpkg-query -W -f='${Version}' pciutils 2>/dev/null || echo unknown)"
    fi
    if [ -r /usr/include/linux/pci_regs.h ]; then
        echo "pci_regs_header_sha256=$(sha256sum /usr/include/linux/pci_regs.h | cut -d' ' -f1)"
    fi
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
    --probe "$ROOT/aer_probe.py" \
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
    -device nvme,bus=rp1,addr=0x0,drive=nvme0,serial=PB1050001
)

{
    printf 'machine=q35,accel=%s\n' "$ACCEL"
    printf 'boot=direct kernel plus initrd with a read-only collector hook; no systemd or cloud-init\n'
    printf 'experiment=AER capability and baseline decode only; no error injection and no config writes\n'
    for arg in "${DEVICE_ARGS[@]}"; do
        printf '%s\n' "${arg//"$WORK"/WORK}"
    done
} > "$RESULTS_DIR/topology-args.txt"

: > "$RESULTS_DIR/boot.log"
: > "$RESULTS_DIR/guest.log"
: > "$RESULTS_DIR/exit-status.txt"

"$QEMU_BIN" \
    -name pb105-aer-taxonomy \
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
    "${DEVICE_ARGS[@]}" &
QEMU_PID=$!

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

echo "qemu_rc=$QEMU_RC" >> "$RESULTS_DIR/exit-status.txt"
if [ "$QEMU_RC" -ne 0 ]; then
    echo "QEMU exited with $QEMU_RC; see $RESULTS_DIR/boot.log" >&2
    exit 1
fi
if ! grep -q 'PB105_GUEST_COLLECTION_END' "$RESULTS_DIR/guest.log"; then
    echo "Collection marker missing; see $RESULTS_DIR/guest.log" >&2
    echo "collection_marker=missing" >> "$RESULTS_DIR/exit-status.txt"
    exit 1
fi
if ! grep -q '^PCI_PROBE_END' "$RESULTS_DIR/guest.log"; then
    echo "AER probe did not finish; see $RESULTS_DIR/guest.log" >&2
    exit 1
fi
if ! grep -q '^AER_PROBE_RC=0' "$RESULTS_DIR/guest.log"; then
    echo "AER probe returned nonzero; see $RESULTS_DIR/guest.log" >&2
    exit 1
fi

"$PYTHON_BIN" "$ROOT/decode_aer.py" \
    --guest-log "$RESULTS_DIR/guest.log" \
    --output "$RESULTS_DIR/decoded-aer.txt"
echo "collection_marker=complete" >> "$RESULTS_DIR/exit-status.txt"
echo "Collection complete: $RESULTS_DIR/guest.log"
