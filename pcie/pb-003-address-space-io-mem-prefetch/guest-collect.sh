#!/bin/bash
# Runs as root during cloud-init. Output goes to the second serial port.
# All PCI configuration accesses are reads; no BAR or Command register is written.
set +e
exec > /dev/ttyS1 2>&1

echo "PB003_GUEST_COLLECTION_BEGIN"
date -u '+guest_time_utc=%Y-%m-%dT%H:%M:%SZ'
uname -srm
if [ -r /etc/os-release ]; then
    . /etc/os-release
    echo "guest_os=${PRETTY_NAME}"
fi
lspci --version
python3 --version

echo
echo "===== lspci -D -nnvvv ====="
lspci -D -nnvvv

echo
echo "===== /proc/ioports ====="
cat /proc/ioports

echo
echo "===== /proc/iomem ====="
cat /proc/iomem

echo
echo "===== BAR space decode from sysfs config ====="
python3 - <<'PY'
import glob
import os
import struct

ROOT = "/sys/bus/pci/devices"
rows = []

def u16(cfg, off):
    return struct.unpack_from("<H", cfg, off)[0]

def u32(cfg, off):
    return struct.unpack_from("<I", cfg, off)[0]

for dev in sorted(glob.glob(ROOT + "/*")):
    bdf = os.path.basename(dev)
    try:
        with open(dev + "/config", "rb", buffering=0) as f:
            cfg = f.read(256)
        with open(dev + "/resource", "r", encoding="ascii") as f:
            res = [line.split() for line in f]
    except OSError as exc:
        print("PB003_READ_ERROR bdf=%s err=%s" % (bdf, exc))
        continue
    if len(cfg) < 0x28 or len(res) < 6:
        continue
    command = u16(cfg, 0x04)
    header_type = cfg[0x0E] & 0x7F
    # Type 00h has BAR0-BAR5 at 0x10-0x24; Type 01h bridge has only BAR0-BAR1
    # at 0x10-0x17, and 0x18 onward is bus/window fields, not BARs.
    bar_limit = 6 if header_type == 0 else 2
    idx = 0
    while idx < bar_limit:
        lo = u32(cfg, 0x10 + 4 * idx)
        if lo == 0:
            idx += 1
            continue
        hi = 0
        if (lo & 1) == 1:
            space = "IO"
            width = 32
            addr_mask = 0xFFFFFFFC
            type_bits = 0
            pref_bit = 0
        else:
            type_bits = (lo >> 1) & 3
            pref_bit = (lo >> 3) & 1
            space = "PREF" if pref_bit else "MEM"
            if type_bits == 2 and idx + 1 < 6:
                hi = u32(cfg, 0x10 + 4 * (idx + 1))
                width = 64
                addr_mask = 0xFFFFFFF0
            else:
                width = 32
                addr_mask = 0xFFFFFFF0
        start = end = flags = 0
        if idx < len(res) and len(res[idx]) >= 3:
            start, end, flags = (int(res[idx][0], 16), int(res[idx][1], 16), int(res[idx][2], 16))
        size = (end - start + 1) if end >= start else 0
        print("PB003_BAR bdf=%s bar=%d space=%s width=%d type_bits=%d pref_bit=%d "
              "raw_lo=0x%08x raw_hi=0x%08x command=0x%04x start=0x%08x end=0x%08x "
              "size=%d flags=0x%x" %
              (bdf, idx, space, width, type_bits, pref_bit, lo, hi, command,
               start, end, size, flags))
        rows.append((bdf, idx, space, width, start, end, size, flags))
        idx += 2 if width == 64 else 1

print("PB003_TABLE BDF          BAR  SPACE  WIDTH  START-END                 SIZE      FLAGS")
for bdf, idx, space, width, start, end, size, flags in rows:
    print("PB003_TABLE %-11s BAR%d  %-5s  %2dbit  %08x-%08x  %-9d 0x%x" %
          (bdf, idx, space, width, start, end, size, flags))
print("PB003_BAR_COUNT=%d" % len(rows))
PY

echo
echo "===== kernel PCI resource messages ====="
if command -v journalctl >/dev/null 2>&1; then
    journalctl -k -b --no-pager -o short-monotonic 2>/dev/null \
        | grep -E 'Linux version|PCI host bridge|root bus resource|legacy IDE quirk|quirk:|BAR .*\[io|BAR .*\[mem|pci_bus .*resource|bridge window' \
        | tail -n 120
else
    dmesg 2>/dev/null \
        | grep -E 'Linux version|PCI host bridge|root bus resource|legacy IDE quirk|quirk:|BAR .*\[io|BAR .*\[mem|pci_bus .*resource|bridge window' \
        | tail -n 120
fi

echo "PB003_GUEST_COLLECTION_END"
sync
echo "PB003_COLLECTION_DONE" > /dev/ttyS0
# The system disk is a disposable overlay and sync has completed.
poweroff -f
