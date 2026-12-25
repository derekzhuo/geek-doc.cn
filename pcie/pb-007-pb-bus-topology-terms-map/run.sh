#!/usr/bin/env bash
# PB-007: boot one disposable QEMU 8.2.2 q35 guest with a multi-root-port,
# two-level PCIe Switch, PCIe-to-PCI bridge and multiple endpoints.
# Collects lspci trees, /proc/iomem (ECAM window), per-device config headers
# and QEMU pci_cfg_* trace events. All guest operations are read-only.
# Set SKIP_QEMU=1 to rebuild run1.log + decoded summary from existing results.
set -euo pipefail

echo "cmd=GUEST_IMAGE=${GUEST_IMAGE:-} bash run.sh"
echo "started_utc=$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
RESULTS_DIR=${RESULTS_DIR:-"$ROOT/results"}
GUEST_IMAGE=${GUEST_IMAGE:-/opt/guest/noble-server-cloudimg-amd64.img}
QEMU_TIMEOUT=${QEMU_TIMEOUT:-1200}
QEMU_BIN=${QEMU_BIN:-qemu-system-x86_64}

mkdir -p "$RESULTS_DIR"
RESULTS_DIR=$(cd "$RESULTS_DIR" && pwd)

assemble() {
    {
        echo "\$ GUEST_IMAGE=$GUEST_IMAGE bash run.sh"
        cat "$RESULTS_DIR/guest-serial.log"
        echo
        echo "===== QEMU trace: pci_cfg_read / pci_cfg_write (excerpt, full trace in results/qemu.trace) ====="
        echo "trace_total_lines=$(wc -l < "$RESULTS_DIR/qemu.trace" | tr -d ' ')"
        echo "----- last 30 pci_cfg_read lines -----"
        grep -E 'pci_cfg_read ' "$RESULTS_DIR/qemu.trace" | tail -n 30
    } > "$RESULTS_DIR/run1.log"

    # 解码器产出逐术语标注清单（terms-annotated.txt）与 stdout 摘要（decoded-summary.txt）
    python3 "$ROOT/decode_terms.py" "$RESULTS_DIR/guest-serial.log" "$RESULTS_DIR/qemu.trace" \
        "$RESULTS_DIR/terms-annotated.txt" > "$RESULTS_DIR/decoded-summary.txt"
    {
        echo
        echo "===== decoded summary: term-to-instance map ====="
        cat "$RESULTS_DIR/decoded-summary.txt"
    } >> "$RESULTS_DIR/run1.log"

    # 脱敏：客户机虚拟网卡的 Device Serial Number 是 QEMU OUI MAC，归一为占位后落盘
    sed -E 's/([0-9A-Fa-f]{2}-){5}[0-9A-Fa-f]{2}/52-54-00-xx-xx-xx/g' "$RESULTS_DIR/run1.log" > "$RESULTS_DIR/run1.log.tmp" && mv "$RESULTS_DIR/run1.log.tmp" "$RESULTS_DIR/run1.log"
}

if [ "${SKIP_QEMU:-0}" = "1" ]; then
    assemble
    echo "===== rebuilt run1.log and decoded summary from existing results ====="
    cat "$RESULTS_DIR/decoded-summary.txt"
    echo "PB007_RUN_COMPLETE results=$RESULTS_DIR"
    exit 0
fi

if [ ! -s "$GUEST_IMAGE" ]; then
    echo "Missing guest image: $GUEST_IMAGE" >&2
    echo "Set GUEST_IMAGE to a local Ubuntu noble amd64 qcow2 image." >&2
    exit 2
fi
GUEST_IMAGE=$(cd "$(dirname "$GUEST_IMAGE")" && pwd)/$(basename "$GUEST_IMAGE")
for tool in "$QEMU_BIN" qemu-img cloud-localds timeout sha256sum python3 base64 sed grep wc; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "Missing required tool: $tool" >&2
        exit 2
    }
done

WORK=$(mktemp -d "${TMPDIR:-/tmp}/pb007-qemu.XXXXXX")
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
instance-id: pb007-nocloud-v1
local-hostname: pb007
EOF

{
    echo '#cloud-config'
    echo 'hostname: pb007'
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
qemu-img create -q -f qcow2 "$WORK/nvme-backend.qcow2" 32M

ACCEL=tcg
if [ -e /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    ACCEL=kvm
fi

# host bridge 00:00.0 (q35); multifunction root ports 00:1c.0 / 00:1c.1 + 00:1d.0
# rp0 (00:1c.0) -> Switch Upstream Port (x3130-upstream) -> 2 Downstream Ports -> edu + nvme
# rp1 (00:1c.1) -> PCIe-to-PCI bridge (pcie-pci-bridge) -> legacy PCI rtl8139
# rp2 (00:1d.0) -> edu directly
DEVICE_ARGS=(
    -device pcie-root-port,id=rp0,bus=pcie.0,addr=0x1c,multifunction=on,chassis=1,slot=1
    -device pcie-root-port,id=rp1,bus=pcie.0,addr=0x1c.1,chassis=2,slot=2
    -device pcie-root-port,id=rp2,bus=pcie.0,addr=0x1d,chassis=3,slot=3
    -device x3130-upstream,id=sw_up,bus=rp0,addr=0x0
    -device xio3130-downstream,id=sw_d0,bus=sw_up,addr=0x0,chassis=4,slot=4
    -device xio3130-downstream,id=sw_d1,bus=sw_up,addr=0x1,chassis=5,slot=5
    -device edu,bus=sw_d0,addr=0x0
    -drive "file=$WORK/nvme-backend.qcow2,if=none,id=nvm0,format=qcow2,cache=unsafe"
    -device nvme,bus=sw_d1,addr=0x0,drive=nvm0,serial=PB007NVME
    -device pcie-pci-bridge,id=p2p,bus=rp1,addr=0x0
    -device rtl8139,bus=p2p,addr=0x1
    -device edu,bus=rp2,addr=0x0
)

{
    printf 'machine=q35,accel=%s\n' "$ACCEL"
    printf '%q\n' "${DEVICE_ARGS[@]}"
} > "$RESULTS_DIR/topology-args.txt"

RAW_GUEST_LOG="$WORK/guest.raw.log"
GUEST_ONLY_LOG="$WORK/guest.only.log"
BOOT_LOG="$WORK/boot.log"
QEMU_TRACE="$RESULTS_DIR/qemu.trace"
: > "$RAW_GUEST_LOG"
: > "$BOOT_LOG"
: > "$QEMU_TRACE"
: > "$RESULTS_DIR/exit-status.txt"

set +e
timeout "${QEMU_TIMEOUT}s" "$QEMU_BIN" \
    -name "pb007-bus-topology-terms-map" \
    -machine "q35,accel=$ACCEL" \
    -cpu max \
    -smp 2 \
    -m 1024 \
    -display none \
    -no-reboot \
    -nic none \
    -drive "file=$WORK/root-overlay.qcow2,format=qcow2,if=virtio,cache=unsafe" \
    -drive "file=$WORK/seed.iso,format=raw,media=cdrom,readonly=on" \
    -serial "file:$BOOT_LOG" \
    -serial "file:$RAW_GUEST_LOG" \
    -trace "enable=pci_cfg_*,file=$QEMU_TRACE" \
    "${DEVICE_ARGS[@]}" &
QEMU_PID=$!
wait "$QEMU_PID"
RC=$?
QEMU_PID=""
set -e

tr -d '\r' < "$RAW_GUEST_LOG" > "$GUEST_ONLY_LOG"
cp "$GUEST_ONLY_LOG" "$RESULTS_DIR/guest-serial.log"
echo "qemu_rc=$RC" | tee -a "$RESULTS_DIR/exit-status.txt"
if [ "$RC" -ne 0 ]; then
    cp "$BOOT_LOG" "$RESULTS_DIR/boot-fail.log" || true
    echo "QEMU exited with $RC; see $BOOT_LOG" >&2
    tail -n 30 "$BOOT_LOG" >&2 || true
    exit 1
fi
if ! grep -q 'PB007_GUEST_COLLECTION_END' "$GUEST_ONLY_LOG"; then
    cp "$BOOT_LOG" "$RESULTS_DIR/boot-fail.log" || true
    echo "Collection marker missing; see $BOOT_LOG" >&2
    tail -n 30 "$BOOT_LOG" >&2 || true
    exit 1
fi
echo "collection_marker=complete" | tee -a "$RESULTS_DIR/exit-status.txt"

assemble

echo
echo "===== complete guest collection and decoded summary ====="
cat "$RESULTS_DIR/decoded-summary.txt"
echo "PB007_RUN_COMPLETE results=$RESULTS_DIR"
