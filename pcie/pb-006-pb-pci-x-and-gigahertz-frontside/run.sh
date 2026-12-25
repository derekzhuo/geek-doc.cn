#!/usr/bin/env bash
# PB-006: boot one disposable QEMU q35 guest with a PCIe Root Port + NVMe Endpoint.
# Collects lspci -D -nnvvv (Capabilities / LnkCap / LnkSta / DevCap), /proc/iomem,
# a targeted setpci read probe, and QEMU pci_cfg_read/pci_cfg_write trace events.
# All guest operations are read-only; no network interface is attached.
set -euo pipefail

echo "cmd=GUEST_IMAGE=$GUEST_IMAGE bash run.sh"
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
WORK=$(mktemp -d "${TMPDIR:-/tmp}/pb006-qemu.XXXXXX")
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

python3 - "$ROOT/guest-collect.sh" "$WORK/guest-collect.sh" <<'PY'
import sys
template, output = sys.argv[1:3]
open(output, "w", encoding="utf-8").write(open(template, "r", encoding="utf-8").read())
PY

cat > "$WORK/meta-data" <<'EOF'
instance-id: pb006-nocloud-v1
local-hostname: pb006
EOF

{
    echo '#cloud-config'
    echo 'hostname: pb006'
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
qemu-img create -q -f raw "$WORK/nvme-disk.img" 8M

ACCEL=tcg
if [ -e /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    ACCEL=kvm
fi

RAW_GUEST_LOG="$WORK/guest.raw.log"
GUEST_ONLY_LOG="$WORK/guest.only.log"
BOOT_LOG="$WORK/boot.log"
QEMU_TRACE="$RESULTS_DIR/qemu.trace"
: > "$RAW_GUEST_LOG"
: > "$BOOT_LOG"
: > "$QEMU_TRACE"
: > "$RESULTS_DIR/exit-status.txt"

cat > "$RESULTS_DIR/topology.txt" <<'EOF'
machine=q35 (Q35 + ICH9), root bus 00
00:1c.0 pcie-root-port (8086:2922), chassis=1, slot=1, downstream bus 01
01:00.0 nvme (1b36:010d) PCIe Endpoint on rp0, serial=PB006, 8 MiB raw backing disk
root disk: virtio-blk (overlay of noble-server-cloudimg-amd64.img)
QEMU trace: pci_cfg_read / pci_cfg_write via -trace "enable=pci_cfg_*,file=results/qemu.trace"
boundary: QEMU models config-space access and device registers, not PCI-X split
          transaction signaling nor PCIe completion TLPs / electrical link training.
EOF

set +e
timeout "${QEMU_TIMEOUT}s" "$QEMU_BIN" \
    -name "pb006-pci-x-completion-model" \
    -machine "q35,accel=$ACCEL" \
    -cpu max \
    -smp 2 \
    -m 1024 \
    -display none \
    -no-reboot \
    -drive "file=$WORK/root-overlay.qcow2,format=qcow2,if=virtio,cache=unsafe" \
    -drive "file=$WORK/seed.iso,format=raw,media=cdrom,readonly=on" \
    -device "pcie-root-port,id=rp0,bus=pcie.0,addr=0x1c,chassis=1,slot=1" \
    -drive "file=$WORK/nvme-disk.img,format=raw,if=none,id=nvm0" \
    -device "nvme,bus=rp0,addr=0x0,drive=nvm0,serial=PB006" \
    -serial "file:$BOOT_LOG" \
    -serial "file:$RAW_GUEST_LOG" \
    -trace "enable=pci_cfg_*,file=$QEMU_TRACE" &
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
if ! grep -q 'PB006_GUEST_COLLECTION_END' "$GUEST_ONLY_LOG"; then
    echo "Collection marker missing; see $BOOT_LOG" >&2
    tail -n 30 "$BOOT_LOG" >&2 || true
    exit 1
fi
echo "collection_marker=complete" | tee -a "$RESULTS_DIR/exit-status.txt"

{
    echo "\$ GUEST_IMAGE=$GUEST_IMAGE bash run.sh"
    cat "$GUEST_ONLY_LOG"
    echo
    echo "===== QEMU trace: pci_cfg_read / pci_cfg_write (excerpt, full trace in results/qemu.trace) ====="
    echo "trace_total_lines=$(wc -l < "$QEMU_TRACE" | tr -d ' ')"
    echo "trace_target_bdf_lines=$(grep -cE 'pci_cfg_(read|write) [^ ]+ (01:00\.0|00:1c\.0) ' "$QEMU_TRACE" || true)"
    echo "----- last 40 pci_cfg_read lines for 01:00.0 / 00:1c.0 -----"
    grep -E 'pci_cfg_read [^ ]+ (01:00\.0|00:1c\.0) ' "$QEMU_TRACE" | tail -n 40
} > "$RESULTS_DIR/run1.log"

python3 "$ROOT/decode_trace.py" "$RESULTS_DIR/guest-serial.log" "$QEMU_TRACE" > "$RESULTS_DIR/decoded-summary.txt"
{
    echo
    echo "===== decoded summary: PCIe capability and config-read trace correlation ====="
    cat "$RESULTS_DIR/decoded-summary.txt"
} >> "$RESULTS_DIR/run1.log"

# 脱敏：客户机虚拟网卡的 Device Serial Number 是 QEMU OUI MAC，归一为占位后落盘
sed -E 's/([0-9A-Fa-f]{2}-){5}[0-9A-Fa-f]{2}/52-54-00-xx-xx-xx/g' "$RESULTS_DIR/run1.log" > "$RESULTS_DIR/run1.log.tmp" && mv "$RESULTS_DIR/run1.log.tmp" "$RESULTS_DIR/run1.log"

echo
echo "===== complete guest collection and decoded summary ====="
cat "$RESULTS_DIR/decoded-summary.txt"
echo "PB006_RUN_COMPLETE results=$RESULTS_DIR"
