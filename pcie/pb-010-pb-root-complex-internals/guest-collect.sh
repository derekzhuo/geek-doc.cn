#!/bin/bash
# Runs as root inside the chroot from the initrd hook; output goes to ttyS1.
set +e
exec > /dev/ttyS1 2>&1

echo "PB010_GUEST_COLLECTION_BEGIN"
date -u '+guest_time_utc=%Y-%m-%dT%H:%M:%SZ'
uname -srm
if [ -r /etc/os-release ]; then
    . /etc/os-release
    echo "guest_os=${PRETTY_NAME}"
fi
echo "kernel_cmdline=$(cat /proc/cmdline)"
lspci --version
echo
echo "===== q35 topology ====="
lspci -D -nn
lspci -tv
echo
echo "===== MCH host bridge 00:00.0 config (PCIEXBAR = offset 0x60) ====="
echo "MCH_ID=$(setpci -s 00:00.0 00.l)"
echo "MCH_PCIEXBAR_LOW=$(setpci -s 00:00.0 60.l)"
echo "MCH_PCIEXBAR_HIGH=$(setpci -s 00:00.0 64.l)"
echo
echo "===== kernel view of PCI windows ====="
grep -E 'PCI|pci|MMCONFIG' /proc/iomem | head -n 20
dmesg 2>/dev/null | grep -E 'PCI: Using configuration|MMCONFIG|pci 0000:00:00.0|pci 0000:01:00.0' | head -n 12
echo
EDU_BDF=$(lspci -D -nn | awk '/\[1234:11e8\]/ {print $1; exit}')
echo "PB010_EDU_BDF=$EDU_BDF"
echo "===== EDU config header (BAR0 at 0x10) ====="
lspci -s "$EDU_BDF" -D -nnvvv
echo "--- config first 64 bytes ---"
lspci -s "$EDU_BDF" -xxx
echo "--- sysfs resource ---"
cat "/sys/bus/pci/devices/$EDU_BDF/resource"
echo
echo "===== traced window: ECAM config read + BAR0 MMIO read ====="
echo "PB010_TRACE_REQUEST"
sleep 3
echo "CFG_BAR0=$(setpci -s "$EDU_BDF" 10.l)"
echo "CFG_ID=$(setpci -s "$EDU_BDF" 00.l)"
echo "CFG_CMD=$(setpci -s "$EDU_BDF" 04.l)"
echo "CFG_MCH_PCIEXBAR=$(setpci -s 00:00.0 60.l)"
python3 - "$EDU_BDF" <<'PY'
import mmap, os, struct, sys
bdf = sys.argv[1]
res = "/sys/bus/pci/devices/%s/resource0" % bdf
fd = os.open(res, os.O_RDONLY)
mm = mmap.mmap(fd, 0x1000, access=mmap.ACCESS_READ)
for off in (0x0, 0x4):
    val = struct.unpack_from("<I", mm, off)[0]
    print("PB010_GUEST tool=mmap resource0 offset=0x%x value=0x%08x" % (off, val))
mm.close()
os.close(fd)
PY
echo "PB010_TRACE_END"
echo
echo "===== negative control: mmap beyond the 1 MiB BAR0 window is rejected ====="
python3 - "$EDU_BDF" <<'PY'
import mmap, os, sys
bdf = sys.argv[1]
res = "/sys/bus/pci/devices/%s/resource0" % bdf
fd = os.open(res, os.O_RDONLY)
try:
    mm = mmap.mmap(fd, 0x200000, access=mmap.ACCESS_READ)  # 2 MiB > 1 MiB file size of resource0
    print("PB010_NEGATIVE unexpected_mmap_ok")
    mm.close()
except (OSError, ValueError) as e:
    print("PB010_NEGATIVE mmap_2MiB_rejected %s: %s" % (type(e).__name__, e))
os.close(fd)
PY
echo "PB010_GUEST_COLLECTION_END"
