#!/bin/bash
# PB-005 客户机采集脚本（cloud-init runcmd 以 root 执行）。
# 输出走第二个串口 /dev/ttyS1；全部为只读采集与把两块 rtl8139 接口拉起以注册中断处理程序。
set +e
exec > /dev/ttyS1 2>&1

echo "PB005_GUEST_COLLECTION_BEGIN"
date -u '+guest_time_utc=%Y-%m-%dT%H:%M:%SZ'
uname -srm
if [ -r /etc/os-release ]; then
    . /etc/os-release
    echo "guest_os=${PRETTY_NAME}"
fi
lspci --version
python3 --version

# 等待两块 rtl8139 被 8139cp 驱动接管（云镜像模块可能延迟加载），必要时显式 modprobe。
for i in $(seq 1 30); do
    ok=1
    for bdf in 0000:00:03.0 0000:00:07.0; do
        [ -d "/sys/bus/pci/devices/$bdf/net" ] || ok=0
    done
    [ "$ok" = "1" ] && break
    modprobe 8139cp >/dev/null 2>&1
    sleep 1
done

echo
echo "===== legacy NIC binding and link-up ====="
for bdf in 0000:00:03.0 0000:00:07.0; do
    drv=$(basename "$(readlink -f "/sys/bus/pci/devices/$bdf/driver" 2>/dev/null)" 2>/dev/null)
    echo "PB005_BIND bdf=$bdf driver=${drv:-none}"
    for netdir in /sys/bus/pci/devices/$bdf/net/*; do
        [ -d "$netdir" ] || continue
        ifn=$(basename "$netdir")
        ip link set dev "$ifn" up 2>&1
        echo "PB005_NETIF bdf=$bdf if=$ifn operstate=$(cat /sys/class/net/$ifn/operstate 2>/dev/null)"
    done
done
sleep 2

echo
echo "===== PCI topology ====="
lspci -D -nn
echo
lspci -tv

echo
echo "===== /proc/iomem interrupt controller regions ====="
grep -iE 'ioapic|hpet|apic' /proc/iomem

echo
echo "===== kernel messages: IOAPIC, PCI interrupt links, MSI ====="
dmesg 2>/dev/null | grep -iE 'IOAPIC|io-apic|ACPI: PCI Interrupt|PCI: Using|MSI' | head -n 30

echo
echo "===== /proc/interrupts ====="
cat /proc/interrupts

echo
echo "===== lspci -D -nnvvv ====="
lspci -D -nnvvv

echo
echo "===== sysfs config and IRQ probe ====="
base64 -d > /tmp/intx_probe.py <<'B64'
__INTX_PROBE_B64__
B64
python3 /tmp/intx_probe.py
echo "PB005_PROBE_RC=$?"

echo
echo "===== IOMMU presence ====="
echo "PB005_IOMMU_DMESG dmar_or_amdv=$(dmesg 2>/dev/null | grep -Eic 'DMAR|AMD-Vi') iommu_word=$(dmesg 2>/dev/null | grep -Eic 'IOMMU')"
dmesg 2>/dev/null | grep -iE 'DMAR|AMD-Vi|IOMMU' | head -n 5 | sed 's/^/PB005_IOMMU_DMESG_LINE /'

echo
echo "PB005_GUEST_COLLECTION_END"
sync
echo "PB005_COLLECTION_DONE" > /dev/ttyS0
poweroff -f
