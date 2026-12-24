#!/usr/bin/env bash
# PB-005: boot one disposable QEMU i440FX guest and collect legacy INTx vs MSI-X evidence.
# Two rtl8139 NICs at slots 3 and 7 share INTA# on the same PIIX3 PIRQ/GSI; virtio-blk uses MSI-X.
# All guest operations are read-only except bringing the two NICs administratively up.
set -euo pipefail

echo "cmd=bash run.sh"
echo "started_utc=$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
RESULTS_DIR=${RESULTS_DIR:-"$ROOT/results"}
GUEST_IMAGE=${GUEST_IMAGE:-/opt/guest/noble-server-cloudimg-amd64.img}
QEMU_TIMEOUT=${QEMU_TIMEOUT:-1200}
QEMU_BIN=${QEMU_BIN:-qemu-system-x86_64}

if [ ! -s "$GUEST_IMAGE" ]; then
    echo "Missing guest image: $GUEST_IMAGE" >&2
    echo "Set GUEST_IMAGE to a local Ubuntu noble amd64 qcow2 image." >&2
    exit 2
fi
GUEST_IMAGE=$(cd "$(dirname "$GUEST_IMAGE")" && pwd)/$(basename "$GUEST_IMAGE")
for tool in "$QEMU_BIN" qemu-img cloud-localds timeout sha256sum python3 base64; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "Missing required tool: $tool" >&2
        exit 2
    }
done

mkdir -p "$RESULTS_DIR"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/pb005-qemu.XXXXXX")
QEMU_PID=""
cleanup() {
    if [ -n "$QEMU_PID" ] && kill -0 "$QEMU_PID" 2>/dev/null; then
        kill "$QEMU_PID" 2>/dev/null || true
    fi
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

python3 - "$ROOT/guest-collect.sh" "$WORK/guest-collect.sh" "$ROOT/intx_probe.py" <<'PY'
import base64
import sys

template, output, probe = sys.argv[1:4]
b64 = base64.encodebytes(open(probe, "rb").read()).decode("ascii").strip()
text = open(template, "r", encoding="utf-8").read()
if "__INTX_PROBE_B64__" not in text:
    raise SystemExit("placeholder __INTX_PROBE_B64__ missing")
open(output, "w", encoding="utf-8").write(text.replace("__INTX_PROBE_B64__", b64))
PY

cat > "$WORK/meta-data" <<'EOF'
instance-id: pb005-nocloud-v1
local-hostname: pb005
EOF

{
    echo '#cloud-config'
    echo 'hostname: pb005'
    echo 'preserve_hostname: false'
    echo 'users: []'
    echo 'ssh_pwauth: false'
    echo 'network:'
    echo '  config: disabled'
    echo 'write_files:'
    echo '  - path: /tmp/guest-collect.sh'
    echo '    permissions: "0755"'
    echo '    content: |'
    sed 's/^/      /' "$WORK/guest-collect.sh"
    echo 'runcmd:'
    echo '  - [bash, /tmp/guest-collect.sh]'
} > "$WORK/user-data"

cloud-localds "$WORK/seed.iso" "$WORK/user-data" "$WORK/meta-data"
qemu-img create -q -f qcow2 -F qcow2 -b "$GUEST_IMAGE" "$WORK/root-overlay.qcow2"

ACCEL=tcg
if [ -e /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    ACCEL=kvm
fi

RAW_GUEST_LOG="$WORK/guest.raw.log"
GUEST_ONLY_LOG="$WORK/guest.only.log"
BOOT_LOG="$WORK/boot.log"
: > "$RAW_GUEST_LOG"
: > "$BOOT_LOG"
: > "$RESULTS_DIR/exit-status.txt"

cat > "$RESULTS_DIR/topology.txt" <<'EOF'
machine=pc (i440FX + PIIX3), root bus 00
00:03.0 rtl8139 (10ec:8139) bus=pci.0, addr=0x3 -> INTA# -> PIIX3 PIRQ router -> IO-APIC GSI 10
00:07.0 rtl8139 (10ec:8139) bus=pci.0, addr=0x7 -> INTA# -> same PIRQ/GSI 10 (shared IRQ 10)
00:04.0 virtio-blk (1af4:1001) root disk -> MSI-X Enable+ Count=3; INTx disabled (command bit10=1)
00:02.0 VGA (1234:1111), 00:01.3 PIIX4 ACPI (8086:7113) -> legacy INTx routing in lspci (ACPI -> IRQ 9)
network: two QEMU user-mode netdevs (n0, n1), no external access needed
note: lspci Interrupt line comes from ACPI/sysfs routing; raw config 0x3c may hold a stale BIOS value
EOF

set +e
timeout "${QEMU_TIMEOUT}s" "$QEMU_BIN" \
    -name "pb005-legacy-intx-dma-heritage" \
    -machine "pc,accel=$ACCEL" \
    -cpu max \
    -smp 2 \
    -m 1024 \
    -display none \
    -no-reboot \
    -drive "file=$WORK/root-overlay.qcow2,format=qcow2,if=virtio,cache=unsafe" \
    -drive "file=$WORK/seed.iso,format=raw,media=cdrom,readonly=on" \
    -netdev user,id=n0 \
    -device rtl8139,netdev=n0,addr=0x3 \
    -netdev user,id=n1 \
    -device rtl8139,netdev=n1,addr=0x7 \
    -serial "file:$BOOT_LOG" \
    -serial "file:$RAW_GUEST_LOG" &
QEMU_PID=$!
wait "$QEMU_PID"
RC=$?
QEMU_PID=""
set -e

tr -d '\r' < "$RAW_GUEST_LOG" > "$GUEST_ONLY_LOG"
cp "$GUEST_ONLY_LOG" "$RESULTS_DIR/guest-serial.log"
echo "qemu_rc=$RC" | tee -a "$RESULTS_DIR/exit-status.txt"
if [ "$RC" -ne 0 ]; then
    echo "QEMU exited with $RC; see $BOOT_LOG" >&2
    tail -n 30 "$BOOT_LOG" >&2 || true
    exit 1
fi
if ! grep -q 'PB005_GUEST_COLLECTION_END' "$GUEST_ONLY_LOG"; then
    echo "Collection marker missing; see $BOOT_LOG" >&2
    tail -n 30 "$BOOT_LOG" >&2 || true
    exit 1
fi
echo "collection_marker=complete" | tee -a "$RESULTS_DIR/exit-status.txt"

{
    echo "\$ GUEST_IMAGE=$GUEST_IMAGE bash run.sh"
    cat "$GUEST_ONLY_LOG"
} > "$RESULTS_DIR/run1.log"

python3 "$ROOT/decode_intx.py" "$RESULTS_DIR/guest-serial.log" > "$RESULTS_DIR/decoded-summary.txt"
{
    echo
    echo "===== decoded summary: legacy INTx sharing vs MSI-X ====="
    cat "$RESULTS_DIR/decoded-summary.txt"
} >> "$RESULTS_DIR/run1.log"

echo
echo "===== complete guest collection and decoded summary ====="
cat "$RESULTS_DIR/run1.log"
echo "PB005_RUN_COMPLETE results=$RESULTS_DIR"
