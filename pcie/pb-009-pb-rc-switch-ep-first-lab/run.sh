#!/usr/bin/env bash
# Boot one disposable Q35 guest with two root ports, two switches and three endpoints.
# The guest sends PCI enumeration output to the second serial port and powers off.
set -euo pipefail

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
for tool in "$QEMU_BIN" qemu-img cloud-localds sha256sum; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "Missing required tool: $tool" >&2
        exit 2
    }
done

mkdir -p "$RESULTS_DIR"
RESULTS_DIR=$(cd "$RESULTS_DIR" && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/pb009-qemu.XXXXXX")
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
        echo "Disposable overlays retained at $WORK"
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
    echo "qemu_timeout_seconds=$QEMU_TIMEOUT"
    if [ -e /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
        echo "accelerator=kvm"
    else
        echo "accelerator=tcg"
    fi
} > "$RESULTS_DIR/environment.txt"

cat > "$WORK/meta-data" <<'EOF'
instance-id: pb009-nocloud-v1
local-hostname: pb009
EOF

{
    echo '#cloud-config'
    echo 'hostname: pb009'
    echo 'preserve_hostname: false'
    echo 'users: []'
    echo 'ssh_pwauth: false'
    echo 'bootcmd:'
    echo '  - |'
    sed 's/^/    /' "$ROOT/guest-collect.sh"
} > "$WORK/user-data"

cloud-localds "$WORK/seed.iso" "$WORK/user-data" "$WORK/meta-data"
qemu-img create -q -f qcow2 -F qcow2 -b "$GUEST_IMAGE" "$WORK/overlay.qcow2"
qemu-img create -q -f qcow2 "$WORK/nvme-backend.qcow2" 64M

ACCEL=tcg
if [ -e /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    ACCEL=kvm
fi

# rp0 -> switch 0 -> edu and switch 1 -> NVMe; rp1 -> edu directly.
DEVICE_ARGS=(
    -device pcie-root-port,id=rp0,bus=pcie.0,addr=0x2,chassis=1,slot=1
    -device pcie-root-port,id=rp1,bus=pcie.0,addr=0x3,chassis=2,slot=2
    -device x3130-upstream,id=up0,bus=rp0,addr=0x0
    -device xio3130-downstream,id=d0,bus=up0,addr=0x0,chassis=3,slot=3
    -device xio3130-downstream,id=d1,bus=up0,addr=0x1,chassis=4,slot=4
    -device edu,bus=d0,addr=0x0
    -device x3130-upstream,id=up1,bus=d1,addr=0x0
    -device xio3130-downstream,id=d2,bus=up1,addr=0x0,chassis=5,slot=5
    -drive "file=$WORK/nvme-backend.qcow2,if=none,id=nvme0,format=qcow2,cache=unsafe"
    -device nvme,bus=d2,addr=0x0,drive=nvme0,serial=PB009NVME
    -device edu,bus=rp1,addr=0x0
)

{
    printf 'machine=q35,accel=%s\n' "$ACCEL"
    printf '%q\n' "${DEVICE_ARGS[@]}"
} > "$RESULTS_DIR/topology-args.txt"

: > "$RESULTS_DIR/switch-topology.boot.log"
: > "$RESULTS_DIR/switch-topology.guest.log"
: > "$RESULTS_DIR/exit-status.txt"

"$QEMU_BIN" \
    -name pb009-switch-topology \
    -machine "q35,accel=$ACCEL" \
    -cpu max \
    -smp 2 \
    -m 1024 \
    -display none \
    -no-reboot \
    -nic none \
    -pidfile "$RESULTS_DIR/qemu.pid" \
    -drive "file=$WORK/overlay.qcow2,format=qcow2,if=virtio,cache=unsafe" \
    -drive "file=$WORK/seed.iso,format=raw,media=cdrom,readonly=on" \
    -serial "file:$RESULTS_DIR/switch-topology.boot.log" \
    -serial "file:$RESULTS_DIR/switch-topology.guest.log" \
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
    echo "QEMU exited with $QEMU_RC; see $RESULTS_DIR/switch-topology.boot.log" >&2
    exit 1
fi
if ! grep -q 'PB009_GUEST_COLLECTION_END' "$RESULTS_DIR/switch-topology.guest.log"; then
    echo "Collection marker missing; see $RESULTS_DIR/switch-topology.boot.log" >&2
    echo "collection_marker=missing" >> "$RESULTS_DIR/exit-status.txt"
    exit 1
fi
echo "collection_marker=complete" >> "$RESULTS_DIR/exit-status.txt"
echo "Collection complete: $RESULTS_DIR/switch-topology.guest.log"
