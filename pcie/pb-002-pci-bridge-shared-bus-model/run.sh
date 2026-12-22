#!/usr/bin/env bash
# Boot one disposable i440FX guest with two levels of conventional PCI bridge.
# The guest reads configuration space and tests edu MMIO through the tree.
set -euo pipefail

echo "cmd=bash run.sh"
echo "started_utc=$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
RESULTS_DIR=${RESULTS_DIR:-"$ROOT/results"}
GUEST_IMAGE=${GUEST_IMAGE:-/opt/guest/noble-server-cloudimg-amd64.img}
QEMU_TIMEOUT=${QEMU_TIMEOUT:-900}
QEMU_BIN=${QEMU_BIN:-qemu-system-x86_64}

if [ ! -s "$GUEST_IMAGE" ]; then
    echo "Missing guest image: $GUEST_IMAGE" >&2
    echo "Set GUEST_IMAGE to a local Ubuntu noble amd64 qcow2 image." >&2
    exit 2
fi
GUEST_IMAGE=$(cd "$(dirname "$GUEST_IMAGE")" && pwd)/$(basename "$GUEST_IMAGE")
for tool in "$QEMU_BIN" qemu-img cloud-localds timeout sha256sum truncate python3; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "Missing required tool: $tool" >&2
        exit 2
    }
done

mkdir -p "$RESULTS_DIR"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/pb002-qemu.XXXXXX")
cleanup() {
    if [ "${KEEP_WORK:-0}" != "1" ]; then
        rm -rf "$WORK"
    else
        echo "Disposable overlays retained at $WORK"
    fi
}
trap cleanup EXIT

{
    echo "date_utc=$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "host_kernel=$(uname -srm)"
    "$QEMU_BIN" --version | head -n 1
    qemu-img --version | head -n 1
    python3 --version
    echo "guest_image=$(basename "$GUEST_IMAGE")"
    echo "guest_sha256=$(sha256sum "$GUEST_IMAGE" | cut -d' ' -f1)"
    echo "qemu_timeout_seconds=$QEMU_TIMEOUT"
    if [ -e /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
        echo "accelerator=kvm"
    else
        echo "accelerator=tcg"
    fi
} > "$RESULTS_DIR/environment.txt"

"$QEMU_BIN" -device pci-bridge,help > "$RESULTS_DIR/qemu-pci-bridge-help.txt" 2>&1 || true

cat > "$WORK/meta-data" <<'EOF'
instance-id: pb002-nocloud-v1
local-hostname: pb002
EOF

{
    echo '#cloud-config'
    echo 'hostname: pb002'
    echo 'preserve_hostname: false'
    echo 'users: []'
    echo 'ssh_pwauth: false'
    echo 'bootcmd:'
    echo '  - |'
    sed 's/^/    /' "$ROOT/guest-collect.sh"
} > "$WORK/user-data"

cloud-localds "$WORK/seed.iso" "$WORK/user-data" "$WORK/meta-data"
qemu-img create -q -f qcow2 -F qcow2 -b "$GUEST_IMAGE" "$WORK/root-overlay.qcow2"
truncate -s 8M "$WORK/extra-blk.raw"

ACCEL=tcg
if [ -e /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    ACCEL=kvm
fi

BOOT_LOG="$RESULTS_DIR/pb002.boot.log"
GUEST_LOG="$RESULTS_DIR/pb002.guest.log"
: > "$BOOT_LOG"
: > "$GUEST_LOG"
: > "$RESULTS_DIR/exit-status.txt"

cat > "$RESULTS_DIR/topology.txt" <<'EOF'
machine=pc (i440FX + PIIX)
pb0: pci-bridge, bus=pci.0, addr=0x3, chassis_nr=1
pb1: pci-bridge, bus=pb0, addr=0x1, chassis_nr=2
edu_a: edu, bus=pb0, addr=0x2
edu_b: edu, bus=pb1, addr=0x1
extra_disk: 8 MiB raw image, virtio-blk-pci, bus=pb1, addr=0x2
network: none
EOF

set +e
timeout "${QEMU_TIMEOUT}s" "$QEMU_BIN" \
    -name "pb002-bridge-tree" \
    -machine "pc,accel=$ACCEL" \
    -cpu max \
    -smp 2 \
    -m 1024 \
    -display none \
    -no-reboot \
    -nic none \
    -drive "file=$WORK/root-overlay.qcow2,format=qcow2,if=virtio,cache=unsafe" \
    -drive "file=$WORK/seed.iso,format=raw,media=cdrom,readonly=on" \
    -drive "file=$WORK/extra-blk.raw,format=raw,if=none,id=extra0,cache=unsafe" \
    -device pci-bridge,id=pb0,bus=pci.0,addr=0x3,chassis_nr=1 \
    -device pci-bridge,id=pb1,bus=pb0,addr=0x1,chassis_nr=2 \
    -device edu,bus=pb0,addr=0x2 \
    -device edu,bus=pb1,addr=0x1 \
    -device virtio-blk-pci,bus=pb1,addr=0x2,drive=extra0 \
    -serial "file:$BOOT_LOG" \
    -serial "file:$GUEST_LOG"
RC=$?
set -e

echo "qemu_rc=$RC" | tee -a "$RESULTS_DIR/exit-status.txt"
if [ "$RC" -ne 0 ]; then
    echo "QEMU exited with $RC; see $BOOT_LOG" >&2
    exit 1
fi
if ! grep -q 'PB002_GUEST_COLLECTION_END' "$GUEST_LOG"; then
    echo "Collection marker missing; see $BOOT_LOG" >&2
    exit 1
fi
echo "collection_marker=complete" | tee -a "$RESULTS_DIR/exit-status.txt"

grep '^PB002_DEV ' "$GUEST_LOG" > "$RESULTS_DIR/registers.jsonl" || true
grep '^PB002_RES ' "$GUEST_LOG" > "$RESULTS_DIR/endpoint-resources.txt" || true
grep '^PB002_MMIO_' "$GUEST_LOG" > "$RESULTS_DIR/mmio-access.txt" || true
python3 "$ROOT/decode_bridge.py" "$GUEST_LOG" | tee "$RESULTS_DIR/decoded-windows.txt"

echo
echo "===== complete guest collection ====="
cat "$GUEST_LOG"
echo "PB002_RUN_COMPLETE results=$RESULTS_DIR"
