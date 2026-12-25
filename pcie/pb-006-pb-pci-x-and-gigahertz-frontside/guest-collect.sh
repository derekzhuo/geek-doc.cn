#!/bin/bash
# PB-006 客户机采集脚本（cloud-init runcmd 以 root 执行）。
# 输出走第二个串口 /dev/ttyS1；全部为只读采集。
set +e
exec > /dev/ttyS1 2>&1

echo "PB006_GUEST_COLLECTION_BEGIN"
date -u '+guest_time_utc=%Y-%m-%dT%H:%M:%SZ'
uname -srm
if [ -r /etc/os-release ]; then
    . /etc/os-release
    echo "guest_os=${PRETTY_NAME}"
fi
lspci --version
python3 --version

echo
echo "===== PCI topology ====="
lspci -D -nn
echo
lspci -tv

echo
echo "===== /proc/iomem ====="
cat /proc/iomem

echo
echo "===== kernel messages: PCIe / NVMe ====="
dmesg 2>/dev/null | grep -iE 'pci|nvme' | head -n 40

echo
echo "===== lspci -D -nnvvv ====="
lspci -D -nnvvv

echo
echo "===== setpci config-space read probe (paired with QEMU pci_cfg_read trace) ====="
echo "PB006_TRACE_PROBE_BEGIN"
echo "PROBE_CMD setpci -s 01:00.0 0x00.w 0x02.w 0x08.l 0x34.b 0x3c.b 0x3d.b"
setpci -s 01:00.0 0x00.w 0x02.w 0x08.l 0x34.b 0x3c.b 0x3d.b | sed 's/^/PB006_EP_CFG /'
echo "PROBE_CMD setpci -s 01:00.0 CAP_EXP+0x02.w"
setpci -s 01:00.0 CAP_EXP+0x02.w | sed 's/^/PB006_EP_EXP_FLAGS /'
echo "PROBE_CMD setpci -s 01:00.0 CAP_EXP+0x04.l"
setpci -s 01:00.0 CAP_EXP+0x04.l | sed 's/^/PB006_EP_DEVCAP /'
echo "PROBE_CMD setpci -s 01:00.0 CAP_EXP+0x0c.l"
setpci -s 01:00.0 CAP_EXP+0x0c.l | sed 's/^/PB006_EP_LNKCAP /'
echo "PROBE_CMD setpci -s 01:00.0 CAP_EXP+0x12.w"
setpci -s 01:00.0 CAP_EXP+0x12.w | sed 's/^/PB006_EP_LNKSTA /'
echo "PROBE_CMD setpci -s 00:1c.0 CAP_EXP+0x12.w"
setpci -s 00:1c.0 CAP_EXP+0x12.w | sed 's/^/PB006_RP_LNKSTA /'
echo "PB006_TRACE_PROBE_END"

echo
echo "PB006_GUEST_COLLECTION_END"
sync
echo "PB006_COLLECTION_DONE" > /dev/ttyS0
poweroff -f
