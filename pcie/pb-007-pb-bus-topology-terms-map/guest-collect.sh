#!/bin/bash
# PB-007 客户机采集脚本（cloud-init runcmd 以 root 执行）。
# 输出走第二个串口 /dev/ttyS1；全部为只读采集。
set +e
exec > /dev/ttyS1 2>&1

echo "PB007_GUEST_COLLECTION_BEGIN"
date -u '+guest_time_utc=%Y-%m-%dT%H:%M:%SZ'
uname -srm
if [ -r /etc/os-release ]; then
    . /etc/os-release
    echo "guest_os=${PRETTY_NAME}"
fi
lspci --version
python3 --version

echo
echo "===== PCI topology: lspci -D -nn ====="
lspci -D -nn

echo
echo "===== PCI topology: lspci -t ====="
lspci -t

echo
echo "===== PCI topology: lspci -tv ====="
lspci -tv

echo
echo "===== /proc/iomem (ECAM and bridge/BAR windows) ====="
cat /proc/iomem

echo
echo "===== per-device config header probe (BDF / Class / Header Type / CapPtr) ====="
python3 - <<'PY'
import glob, os
for cfg in sorted(glob.glob('/sys/bus/pci/devices/*/config')):
    bdf = os.path.basename(os.path.dirname(cfg))
    try:
        with open(cfg, 'rb') as f:
            d = f.read(64)
    except Exception as e:
        print('PB007_CFG_ERR bdf=%s err=%s' % (bdf, e))
        continue
    if len(d) < 64:
        print('PB007_CFG_ERR bdf=%s short=%d' % (bdf, len(d)))
        continue
    vid = int.from_bytes(d[0:2], 'little')
    did = int.from_bytes(d[2:4], 'little')
    cmd = int.from_bytes(d[4:6], 'little')
    sts = int.from_bytes(d[6:8], 'little')
    rid = d[8]
    progif = d[9]
    subclass = d[10]
    baseclass = d[11]
    hdr = d[14] & 0x7f
    cap = d[0x34] if hdr == 0 else d[0x34]
    bar0 = int.from_bytes(d[0x10:0x14], 'little')
    sec_bus = d[0x19]
    sub_bus = d[0x1a]
    print('PB007_CFG bdf=%s vendor=%04x device=%04x class=%02x%02x%02x header_type=0x%02x cap_ptr=0x%02x cmd=0x%04x status=0x%04x bar0=0x%08x sec_bus=0x%02x sub_bus=0x%02x' % (
        bdf, vid, did, baseclass, subclass, progif, hdr, cap, cmd, sts, bar0, sec_bus, sub_bus))
PY

echo
echo "===== lspci -D -nnvvv (Class / Header Type / Capabilities / BARs) ====="
lspci -D -nnvvv

echo
echo "===== kernel messages: pci / pcie / switch ====="
dmesg 2>/dev/null | grep -iE 'pci|pcie|acpi' | head -n 30

echo
echo "PB007_GUEST_COLLECTION_END"
sync
echo "PB007_COLLECTION_DONE" > /dev/ttyS0
poweroff -f
