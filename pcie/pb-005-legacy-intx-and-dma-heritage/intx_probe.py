#!/usr/bin/env python3
"""PB-005 客户机侧探针：从 sysfs 配置空间和 /proc/interrupts 读取中断路由证据。

只读。输出两类结构化行，供主机侧解码器逐项核对：
  PB005_PCI  bdf/id/Command 位/Interrupt Line 与 Pin/驱动/能力列表
  PB005_IRQ  /proc/interrupts 中 IO-APIC 与 PCI-MSI 行，附 /sys/kernel/irq/<n> 属性
"""
import os
import re
import struct

DEV = '/sys/bus/pci/devices'
PINS = {0: 'none', 1: 'A', 2: 'B', 3: 'C', 4: 'D'}
CHIPS = ('IO-APIC', 'PCI-MSI', 'PCI-MSIX')


def read_caps(cfg, status, hdr):
    caps = []
    if not (status & 0x10) or hdr not in (0, 1, 2):
        return caps
    ptr = cfg[0x34]
    seen = set()
    while ptr and ptr not in seen and 0x40 <= ptr <= 0xfc:
        seen.add(ptr)
        cid, nxt = cfg[ptr], cfg[ptr + 1]
        if cid == 0x01:
            caps.append('PM')
        elif cid == 0x05:
            m = struct.unpack_from('<H', cfg, ptr + 2)[0]
            caps.append('MSI(ctrl=0x%04x,en=%d,64=%d,pvm=%d)' %
                        (m, m & 1, (m >> 7) & 1, (m >> 8) & 1))
        elif cid == 0x09:
            caps.append('Vendor')
        elif cid == 0x10:
            caps.append('PCIe')
        elif cid == 0x11:
            m = struct.unpack_from('<H', cfg, ptr + 2)[0]
            caps.append('MSIX(ctrl=0x%04x,en=%d,size=%d)' %
                        (m, (m >> 15) & 1, (m & 0x7ff) + 1))
        else:
            caps.append('CAP_%02x' % cid)
        ptr = nxt
    return caps


def driver_of(bdf):
    p = os.path.join(DEV, bdf, 'driver')
    if os.path.islink(p):
        return os.path.basename(os.path.realpath(p))
    return 'none'


def dump_pci():
    for bdf in sorted(os.listdir(DEV)):
        path = os.path.join(DEV, bdf, 'config')
        if not os.path.exists(path):
            continue
        with open(path, 'rb') as f:
            cfg = f.read(256)
        if len(cfg) < 0x40:
            continue
        vid, did = struct.unpack_from('<HH', cfg, 0)
        cmd, status = struct.unpack_from('<HH', cfg, 4)
        hdr = cfg[0x0e] & 0x7f
        line, pin = cfg[0x3c], cfg[0x3d]
        try:
            sys_irq = int(open(os.path.join(DEV, bdf, 'irq'), encoding='utf-8').read().strip())
        except Exception:
            sys_irq = -1
        caps = ';'.join(read_caps(cfg, status, hdr)) or 'none'
        print('PB005_PCI bdf=%s id=%04x:%04x hdr=0x%02x cmd=0x%04x io=%d mem=%d '
              'busmaster=%d intx_disable=%d int_line=0x%02x pin=%s sysfs_irq=%d driver=%s caps=%s' % (
                  bdf, vid, did, hdr, cmd, cmd & 1, (cmd >> 1) & 1, (cmd >> 2) & 1,
                  (cmd >> 10) & 1, line, PINS.get(pin, str(pin)), sys_irq, driver_of(bdf), caps))


def dump_irq():
    lines = open('/proc/interrupts', encoding='utf-8').read().splitlines()
    cpus = lines[0].split()
    for raw in lines[1:]:
        m = re.match(r'^\s*(\d+):\s+(.*)$', raw)
        if not m:
            continue
        irq = int(m.group(1))
        toks = m.group(2).split()
        if len(toks) < len(cpus) + 1:
            continue
        counts = toks[:len(cpus)]
        rest = toks[len(cpus):]
        chip = rest[0]
        if not (chip in CHIPS or chip.startswith('PCI-MSIX-') or chip.startswith('PCI-MSI-')):
            continue
        hwirq = rest[1] if len(rest) > 1 else '-'
        actions = ' '.join(rest[2:]) if len(rest) > 2 else '(none)'
        names = [a.strip() for a in actions.split(',') if a.strip()]
        base = '/sys/kernel/irq/%d' % irq
        sys_actions = '?'
        sys_type = '?'
        sys_chip = '?'
        if os.path.isdir(base):
            ap = os.path.join(base, 'actions')
            tp = os.path.join(base, 'type')
            cp = os.path.join(base, 'chip_name')
            if os.path.exists(ap):
                sys_actions = open(ap, encoding='utf-8').read().strip() or '(empty)'
            if os.path.exists(tp):
                sys_type = open(tp, encoding='utf-8').read().strip()
            if os.path.exists(cp):
                sys_chip = open(cp, encoding='utf-8').read().strip()
        print('PB005_IRQ irq=%d counts=%s chip=%s hwirq=%s names=%d '
              'actions=[%s] sysfs_chip=%s sysfs_type=%s sysfs_actions=[%s]' % (
                  irq, '/'.join(counts), chip, hwirq, len(names), ', '.join(names),
                  sys_chip, sys_type, sys_actions))


def dump_iommu():
    entries = sorted(os.listdir('/sys/class/iommu')) if os.path.isdir('/sys/class/iommu') else []
    groups = []
    if os.path.isdir('/sys/kernel/iommu_groups'):
        groups = [x for x in os.listdir('/sys/kernel/iommu_groups') if x.isdigit()]
    print('PB005_IOMMU sysfs_entries=%d iommu_groups=%d entries=[%s]' % (
        len(entries), len(groups), ', '.join(entries)))


if __name__ == '__main__':
    print('PB005_PROBE_BEGIN')
    dump_pci()
    dump_irq()
    dump_iommu()
    print('PB005_PROBE_END')
