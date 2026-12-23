#!/usr/bin/env bash
# Boot one disposable i440FX guest and collect PCI configuration-access evidence:
# setpci reads, direct CF8/CFC port reads, and the QEMU pci_cfg_read trace window.
# All PCI configuration accesses are read-only.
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
for tool in "$QEMU_BIN" qemu-img cloud-localds timeout sha256sum truncate python3 gcc base64; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "Missing required tool: $tool" >&2
        exit 2
    }
done

mkdir -p "$RESULTS_DIR"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/pb004-qemu.XXXXXX")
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
    gcc --version | head -n 1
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

gcc -O2 -Wall -o "$WORK/cf8_probe" "$ROOT/cf8_probe.c"
python3 - "$ROOT/guest-collect.sh" "$WORK/guest-collect.sh" "$WORK/cf8_probe" <<'PY'
import base64
import sys

template, output, binary = sys.argv[1:4]
png = base64.encodebytes(open(binary, "rb").read()).decode("ascii").strip()
text = open(template, "r", encoding="utf-8").read()
if "__CF8_PROBE_B64__" not in text:
    raise SystemExit("placeholder __CF8_PROBE_B64__ missing")
open(output, "w", encoding="utf-8").write(text.replace("__CF8_PROBE_B64__", png))
PY

cat > "$WORK/meta-data" <<'EOF'
instance-id: pb004-nocloud-v1
local-hostname: pb004
EOF

{
    echo '#cloud-config'
    echo 'hostname: pb004'
    echo 'preserve_hostname: false'
    echo 'users: []'
    echo 'ssh_pwauth: false'
    echo 'bootcmd:'
    echo '  - |'
    sed 's/^/    /' "$WORK/guest-collect.sh"
} > "$WORK/user-data"

cloud-localds "$WORK/seed.iso" "$WORK/user-data" "$WORK/meta-data"
qemu-img create -q -f qcow2 -F qcow2 -b "$GUEST_IMAGE" "$WORK/root-overlay.qcow2"

ACCEL=tcg
if [ -e /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    ACCEL=kvm
fi

BOOT_LOG="$RESULTS_DIR/pb004.boot.log"
RAW_GUEST_LOG="$WORK/guest.raw.log"
GUEST_ONLY_LOG="$WORK/guest.only.log"
TRACE_WORK="$WORK/pci-cfg-read.trace"
: > "$BOOT_LOG"
: > "$RAW_GUEST_LOG"
: > "$TRACE_WORK"
: > "$RESULTS_DIR/exit-status.txt"
: > "$RESULTS_DIR/qmp-trace-control.txt"

cat > "$RESULTS_DIR/topology.txt" <<'EOF'
machine=pc (i440FX + PIIX)
root_bus=00
pb0: pci-bridge, bus=pci.0, addr=0x3, chassis_nr=1  -> P/S/S 00/01/02
pb1: pci-bridge, bus=pb0, addr=0x1, chassis_nr=2   -> P/S/S 01/02/02
edu_a: edu, bus=pb0, addr=0x2                      -> 01:02.0
edu_b: edu, bus=pb1, addr=0x1                      -> 02:01.0
onboard: root-bus VGA (00:02.0), PIIX3 ISA/IDE (00:01.x), PIIX4 ACPI (00:01.3), virtio-blk root disk (00:04.0)
network: none
trace_event=pci_cfg_read (enabled only between PB004_TRACE_REQUEST and PB004_TRACE_END)
EOF

set +e
timeout "${QEMU_TIMEOUT}s" "$QEMU_BIN" \
    -name "pb004-pci-config-legacy" \
    -machine "pc,accel=$ACCEL" \
    -cpu max \
    -smp 2 \
    -m 1024 \
    -display none \
    -no-reboot \
    -nic none \
    -drive "file=$WORK/root-overlay.qcow2,format=qcow2,if=virtio,cache=unsafe" \
    -drive "file=$WORK/seed.iso,format=raw,media=cdrom,readonly=on" \
    -device pci-bridge,id=pb0,bus=pci.0,addr=0x3,chassis_nr=1 \
    -device pci-bridge,id=pb1,bus=pb0,addr=0x1,chassis_nr=2 \
    -device edu,bus=pb0,addr=0x2 \
    -device edu,bus=pb1,addr=0x1 \
    -serial "file:$BOOT_LOG" \
    -serial "file:$RAW_GUEST_LOG" \
    -qmp "unix:$WORK/qmp.sock,server=on,wait=off" \
    -trace "file=$TRACE_WORK" &
QEMU_PID=$!

wait_marker() {
    local marker="$1"
    local limit=$(( $2 * 5 ))
    local waited=0
    while [ "$waited" -lt "$limit" ]; do
        if grep -q "^${marker}" "$RAW_GUEST_LOG" 2>/dev/null; then
            return 0
        fi
        if ! kill -0 "$QEMU_PID" 2>/dev/null; then
            return 1
        fi
        sleep 0.2
        waited=$((waited + 1))
    done
    return 1
}

if wait_marker "PB004_TRACE_REQUEST" "$QEMU_TIMEOUT"; then
    python3 "$ROOT/qmp_trace.py" "$WORK/qmp.sock" enable \
        | tee -a "$RESULTS_DIR/qmp-trace-control.txt"
else
    echo "PB004_TRACE_ERROR request marker not observed" | tee -a "$RESULTS_DIR/qmp-trace-control.txt"
fi

if wait_marker "PB004_TRACE_END" "$QEMU_TIMEOUT"; then
    if kill -0 "$QEMU_PID" 2>/dev/null; then
        python3 "$ROOT/qmp_trace.py" "$WORK/qmp.sock" disable \
            | tee -a "$RESULTS_DIR/qmp-trace-control.txt"
    fi
else
    echo "PB004_TRACE_ERROR end marker not observed" | tee -a "$RESULTS_DIR/qmp-trace-control.txt"
fi

wait "$QEMU_PID"
RC=$?
QEMU_PID=""
set -e

tr -d '\r' < "$RAW_GUEST_LOG" > "$GUEST_ONLY_LOG"
cp "$GUEST_ONLY_LOG" "$RESULTS_DIR/guest-serial.log"
cp "$TRACE_WORK" "$RESULTS_DIR/qemu-trace.log"

{
    echo "\$ GUEST_IMAGE=/opt/guest/noble-server-cloudimg-amd64.img bash run.sh"
    cat "$GUEST_ONLY_LOG"
    echo
    echo "===== QEMU trace window: pci_cfg_read (raw lines) ====="
    cat "$TRACE_WORK"
} > "$RESULTS_DIR/run1.log"

echo "qemu_rc=$RC" | tee -a "$RESULTS_DIR/exit-status.txt"
if [ "$RC" -ne 0 ]; then
    echo "QEMU exited with $RC; see $BOOT_LOG" >&2
    exit 1
fi
if ! grep -q 'PB004_GUEST_COLLECTION_END' "$GUEST_ONLY_LOG"; then
    echo "Collection marker missing; see $BOOT_LOG" >&2
    exit 1
fi
if ! grep -q '^pci_cfg_read ' "$TRACE_WORK"; then
    echo "No pci_cfg_read trace lines captured" >&2
    exit 1
fi
echo "collection_marker=complete" | tee -a "$RESULTS_DIR/exit-status.txt"

python3 "$ROOT/decode_cf8.py" "$RESULTS_DIR/run1.log" | tee "$RESULTS_DIR/decoded-summary.txt"
{
    echo
    echo "===== decoded summary: guest reads vs pci_cfg_read trace ====="
    cat "$RESULTS_DIR/decoded-summary.txt"
} >> "$RESULTS_DIR/run1.log"

echo
echo "===== complete guest collection and trace window ====="
cat "$RESULTS_DIR/run1.log"
echo "PB004_RUN_COMPLETE results=$RESULTS_DIR"
