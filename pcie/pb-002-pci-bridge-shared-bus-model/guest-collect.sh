#!/bin/bash
# Runs as root during cloud-init. Output goes to the second serial port.
# Read-only with respect to PCI configuration space; the only device write is
# the edu liveness register after its BAR and memory decode are already active.
set +e
exec > /dev/ttyS1 2>&1

echo "PB002_GUEST_COLLECTION_BEGIN"
date -u '+guest_time_utc=%Y-%m-%dT%H:%M:%SZ'
uname -srm
if [ -r /etc/os-release ]; then
    . /etc/os-release
    echo "guest_os=${PRETTY_NAME}"
fi
lspci --version
python3 --version

echo
echo "===== lspci -tv ====="
lspci -tv

echo
echo "===== lspci -D -nn ====="
lspci -D -nn

echo
echo "===== bridge and endpoint detail ====="
for bdf in $(lspci -D | awk '/PCI bridge|Host bridge|Unclassified device|Virtio block|SCSI storage/ {print $1}'); do
    echo "--- $bdf ---"
    lspci -D -vv -s "$bdf"
done

echo
echo "===== explicit setpci dword reads ====="
for bdf in $(lspci -D | awk '/Host bridge|PCI bridge/ {print $1}'); do
    for off in 18 1c 20 24 28 2c 30; do
        value=$(setpci -s "$bdf" "0x${off}.l" 2>&1)
        echo "PB002_SETPCI bdf=$bdf offset=0x${off} width=4 value=$value"
    done
done

echo
echo "===== raw configuration hexdumps for host bridge and PCI bridges ====="
for bdf in $(lspci -D | awk '/Host bridge|PCI bridge/ {print $1}'); do
    echo "--- $bdf ---"
    lspci -D -xxx -s "$bdf"
done

echo
echo "===== raw configuration registers and resource files ====="
python3 - <<'PY'
import glob
import json
import mmap
import os
import struct

ROOT = "/sys/bus/pci/devices"
records = []

for dev in sorted(glob.glob(ROOT + "/*")):
    bdf = os.path.basename(dev)
    try:
        with open(dev + "/config", "rb", buffering=0) as f:
            cfg = f.read(256)
    except OSError as exc:
        print("PB002_CFG_READ_ERROR bdf=%s err=%s" % (bdf, exc))
        continue
    if len(cfg) < 64:
        continue

    vendor, device = struct.unpack_from("<HH", cfg, 0x00)
    command, status = struct.unpack_from("<HH", cfg, 0x04)
    prog_if = cfg[0x09]
    subclass = cfg[0x0A]
    base_class = cfg[0x0B]
    header_type = cfg[0x0E] & 0x7F
    bus = int(bdf.split(":")[1], 16)

    is_host_bridge = base_class == 0x06 and subclass == 0x00
    # Keep host bridges, all PCI-to-PCI bridges, and everything below root bus 00.
    if not (is_host_bridge or header_type == 1 or bus != 0
            or (vendor == 0x1234 and device == 0x11E8)):
        continue

    rec = {
        "bdf": bdf,
        "vendor": "0x%04x" % vendor,
        "device": "0x%04x" % device,
        "class": "0x%06x" % ((base_class << 16) | (subclass << 8) | prog_if),
        "header_type": "0x%02x" % header_type,
        "command": "0x%04x" % command,
        "status": "0x%04x" % status,
    }

    if header_type == 1 and len(cfg) >= 0x40:
        u16 = lambda off: struct.unpack_from("<H", cfg, off)[0]
        u32 = lambda off: struct.unpack_from("<I", cfg, off)[0]
        rec.update({
            "primary": "0x%02x" % cfg[0x18],
            "secondary": "0x%02x" % cfg[0x19],
            "subordinate": "0x%02x" % cfg[0x1A],
            "secondary_latency": "0x%02x" % cfg[0x1B],
            "io_base": "0x%02x" % cfg[0x1C],
            "io_limit": "0x%02x" % cfg[0x1D],
            "secondary_status": "0x%04x" % u16(0x1E),
            "mem_base": "0x%04x" % u16(0x20),
            "mem_limit": "0x%04x" % u16(0x22),
            "pf_base": "0x%04x" % u16(0x24),
            "pf_limit": "0x%04x" % u16(0x26),
            "pf_base_hi": "0x%08x" % u32(0x28),
            "pf_limit_hi": "0x%08x" % u32(0x2C),
            "io_base_hi": "0x%04x" % u16(0x30),
            "io_limit_hi": "0x%04x" % u16(0x32),
            "bridge_control": "0x%04x" % u16(0x3E),
            "cfg18_dword": "0x%08x" % u32(0x18),
            "cfg1c_dword": "0x%08x" % u32(0x1C),
            "cfg20_dword": "0x%08x" % u32(0x20),
            "cfg24_dword": "0x%08x" % u32(0x24),
            "cfg28_dword": "0x%08x" % u32(0x28),
            "cfg2c_dword": "0x%08x" % u32(0x2C),
            "cfg30_dword": "0x%08x" % u32(0x30),
        })

    records.append(rec)
    print("PB002_DEV " + json.dumps(rec, sort_keys=True))

    try:
        with open(dev + "/resource", "r", encoding="ascii") as rf:
            for index, line in enumerate(rf):
                if index >= 13:
                    break
                values = line.split()
                if len(values) >= 3 and values[0] != "0x0000000000000000":
                    print("PB002_RES bdf=%s index=%d %s" % (bdf, index, line.strip()))
    except OSError as exc:
        print("PB002_RES_READ_ERROR bdf=%s err=%s" % (bdf, exc))

print("PB002_DEV_COUNT=%d" % len(records))

# Exercise a CPU MMIO access to each edu endpoint through the bridge tree.
# This is deliberately not an I/O-port test and does not rewrite bridge windows.
for rec in records:
    if rec["vendor"] != "0x1234" or rec["device"] != "0x11e8":
        continue
    bdf = rec["bdf"]
    dev = ROOT + "/" + bdf
    try:
        with open(dev + "/resource", "r", encoding="ascii") as rf:
            fields = rf.readline().split()
        start, end, flags = int(fields[0], 16), int(fields[1], 16), int(fields[2], 16)
        print("PB002_MMIO_BAR bdf=%s start=0x%x end=0x%x flags=0x%x command=%s"
              % (bdf, start, end, flags, rec["command"]))
        if start == 0 or end < start or (int(rec["command"], 16) & 0x2) == 0:
            print("PB002_MMIO_SKIP bdf=%s reason=bar-or-mem-decode-unavailable" % bdf)
            continue
        fd = os.open(dev + "/resource0", os.O_RDWR | os.O_SYNC)
        try:
            mapping = mmap.mmap(fd, 4096, flags=mmap.MAP_SHARED,
                                prot=mmap.PROT_READ | mmap.PROT_WRITE)
            try:
                ident = struct.unpack_from("<I", mapping, 0x00)[0]
                old_liveness = struct.unpack_from("<I", mapping, 0x04)[0]
                struct.pack_into("<I", mapping, 0x04, 0x12345678)
                new_liveness = struct.unpack_from("<I", mapping, 0x04)[0]
                print("PB002_MMIO_ACCESS bdf=%s id=0x%08x liveness_before=0x%08x "
                      "write=0x12345678 liveness_after=0x%08x"
                      % (bdf, ident, old_liveness, new_liveness))
            finally:
                mapping.close()
        finally:
            os.close(fd)
    except Exception as exc:
        print("PB002_MMIO_ERROR bdf=%s err=%r" % (bdf, exc))
PY

echo
echo "===== /proc/iomem PCI rows ====="
grep -E 'PCI Bus|virtio|edu|1234' /proc/iomem || true

echo
echo "===== kernel PCI resource messages ====="
if command -v journalctl >/dev/null 2>&1; then
    journalctl -k -b --no-pager -o short-monotonic 2>/dev/null \
        | grep -E 'Linux version|PCI host bridge|pci 0000:|pci_bus .*resource|PCI bridge to' \
        | tail -n 240
else
    dmesg 2>/dev/null | grep -E 'PCI host bridge|pci 0000:|pci_bus .*resource|PCI bridge to' | tail -n 240
fi

echo "PB002_GUEST_COLLECTION_END"
sync
echo "PB002_COLLECTION_DONE" > /dev/ttyS0
# The system disk is a disposable overlay and sync has completed.
poweroff -f
