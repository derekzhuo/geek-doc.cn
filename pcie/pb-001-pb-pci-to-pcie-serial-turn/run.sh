#!/usr/bin/env bash
# Boot two disposable Ubuntu cloud guests and collect PCI enumeration output.
# No login, password, SSH key, or network interface is configured.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
RESULTS_DIR=${RESULTS_DIR:-"$ROOT/results"}
GUEST_IMAGE=${GUEST_IMAGE:-/opt/guest/noble-server-cloudimg-amd64.img}
QEMU_TIMEOUT=${QEMU_TIMEOUT:-600}
QEMU_BIN=${QEMU_BIN:-qemu-system-x86_64}

if [ ! -s "$GUEST_IMAGE" ]; then
    echo "Missing guest image: $GUEST_IMAGE" >&2
    echo "Set GUEST_IMAGE to a local Ubuntu noble amd64 qcow2 image." >&2
    exit 2
fi
# The overlay lives in another directory, so its backing-file path must be absolute.
GUEST_IMAGE=$(cd "$(dirname "$GUEST_IMAGE")" && pwd)/$(basename "$GUEST_IMAGE")
for tool in "$QEMU_BIN" qemu-img cloud-localds timeout sha256sum; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "Missing required tool: $tool" >&2
        exit 2
    }
done

mkdir -p "$RESULTS_DIR"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/pb001-qemu.XXXXXX")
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
instance-id: pb001-nocloud-v1
local-hostname: pb001
EOF

{
    echo '#cloud-config'
    echo 'hostname: pb001'
    echo 'preserve_hostname: false'
    echo 'users: []'
    echo 'ssh_pwauth: false'
    echo 'bootcmd:'
    echo '  - |'
    # Run before unrelated first-boot configuration such as SSH host-key generation.
    sed 's/^/    /' "$ROOT/guest-collect.sh"
} > "$WORK/user-data"

cloud-localds "$WORK/seed.iso" "$WORK/user-data" "$WORK/meta-data"

ACCEL=tcg
if [ -e /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    ACCEL=kvm
fi

run_guest() {
    local name=$1
    local machine=$2
    shift 2
    local overlay="$WORK/$name-overlay.qcow2"
    local boot_log="$RESULTS_DIR/$name.boot.log"
    local guest_log="$RESULTS_DIR/$name.guest.log"
    local rc=0

    qemu-img create -q -f qcow2 -F qcow2 -b "$GUEST_IMAGE" "$overlay"
    : > "$boot_log"
    : > "$guest_log"

    set +e
    timeout "${QEMU_TIMEOUT}s" "$QEMU_BIN" \
        -name "pb001-$name" \
        -machine "$machine,accel=$ACCEL" \
        -cpu max \
        -smp 2 \
        -m 768 \
        -display none \
        -no-reboot \
        -nic none \
        -drive "file=$overlay,format=qcow2,if=virtio,cache=unsafe" \
        -drive "file=$WORK/seed.iso,format=raw,media=cdrom,readonly=on" \
        -serial "file:$boot_log" \
        -serial "file:$guest_log" \
        "$@"
    rc=$?
    set -e

    echo "${name}_qemu_rc=$rc" >> "$RESULTS_DIR/exit-status.txt"
    if [ "$rc" -ne 0 ]; then
        echo "$name: QEMU exited with $rc; see $boot_log" >&2
        return 1
    fi
    if ! grep -q 'PB001_GUEST_COLLECTION_END' "$guest_log"; then
        echo "$name: collection marker missing; see $boot_log" >&2
        return 1
    fi
    echo "$name: collection complete"
}

: > "$RESULTS_DIR/exit-status.txt"

# The QEMU "pc" machine is the i440fx/PIIX platform.
# Two edu endpoints share the secondary bus behind one conventional PCI bridge.
run_guest legacy-pci pc \
    -device pci-bridge,id=pb0,bus=pci.0,addr=0x3,chassis_nr=1 \
    -device edu,bus=pb0,addr=0x1 \
    -device edu,bus=pb0,addr=0x2

# Each edu endpoint sits below its own PCIe root port and secondary bus.
run_guest pcie-root q35 \
    -device pcie-root-port,id=rp0,bus=pcie.0,addr=0x2,chassis=1,slot=1 \
    -device pcie-root-port,id=rp1,bus=pcie.0,addr=0x3,chassis=2,slot=2 \
    -device edu,bus=rp0,addr=0x0 \
    -device edu,bus=rp1,addr=0x0

echo "Logs written to $RESULTS_DIR"
