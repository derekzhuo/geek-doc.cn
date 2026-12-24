#!/usr/bin/env python3
"""PB-005 主机侧解码器：从客户机串口日志核对 legacy INTx 共享、IO-APIC 路由与 MSI-X 对照。

输入：results/guest-serial.log（run.sh 生成，tr -d '\r' 归一化）
输出：逐条断言与最终读数摘要，供 results/decoded-summary.txt 与 run1.log 追加。
"""
import re
import sys

path = sys.argv[1] if len(sys.argv) > 1 else 'results/guest-serial.log'
text = open(path, encoding='utf-8', errors='replace').read()
errors = []

pci = {}
for m in re.finditer(r'^PB005_PCI (.*)$', text, re.M):
    kv = dict(re.findall(r'(\w+)=(\S+)', m.group(1)))
    pci[kv['bdf']] = kv

irqs = {}
for m in re.finditer(r'^PB005_IRQ (.*)$', text, re.M):
    line = m.group(1)
    irq = int(re.search(r'irq=(\d+)', line).group(1))
    actions = re.search(r'actions=\[([^\]]*)\]', line).group(1)
    row = {
        'chip': re.search(r'chip=(\S+)', line).group(1),
        'hwirq': re.search(r'hwirq=(\S+)', line).group(1),
        'counts': re.search(r'counts=(\S+)', line).group(1),
        'names': int(re.search(r'names=(\d+)', line).group(1)),
        'actions': [a.strip() for a in actions.split(',') if a.strip()],
        'sysfs_chip': (re.search(r'sysfs_chip=(\S+)', line) or [None, '?'])[1],
        'sysfs_type': (re.search(r'sysfs_type=(\S+)', line) or [None, '?'])[1],
    }
    irqs[irq] = row

netif = {}
for m in re.finditer(r'^PB005_NETIF bdf=(\S+) if=(\S+) operstate=(\S+)', text, re.M):
    netif[m.group(1)] = m.group(2)

iommu = re.search(r'^PB005_IOMMU sysfs_entries=(\d+) iommu_groups=(\d+)', text, re.M)
iommu_dmesg = re.search(r'^PB005_IOMMU_DMESG dmar_or_amdv=(\d+) iommu_word=(\d+)', text, re.M)

legacy = [b for b, d in sorted(pci.items()) if d.get('id') == '10ec:8139']
msix = [b for b, d in sorted(pci.items()) if 'MSIX(' in d.get('caps', '')]

print('PB005_SUMMARY legacy_devices=%d %s' % (len(legacy), ','.join(legacy)))
if len(legacy) != 2:
    errors.append('expected 2 rtl8139 legacy NICs, found %d' % len(legacy))

routed = []
for bdf in legacy:
    d = pci[bdf]
    if d.get('pin') != 'A':
        errors.append('%s pin is %s, expected A' % (bdf, d.get('pin')))
    if d.get('busmaster') != '1':
        errors.append('%s BusMaster not enabled' % bdf)
    if d.get('caps') != 'none' or 'MSI' in d.get('caps', ''):
        errors.append('%s unexpected capabilities: %s' % (bdf, d.get('caps')))
    irq = int(d.get('sysfs_irq', '-1'))
    routed.append(irq)
    print('PB005_SUMMARY legacy bdf=%s pin=%s sysfs_irq=%d cfg_int_line=0x%s busmaster=%s driver=%s caps=%s' % (
        bdf, d.get('pin'), irq, d.get('int_line'), d.get('busmaster'), d.get('driver'), d.get('caps')))

if len(set(routed)) == 1 and routed[0] > 0:
    irq = routed[0]
    row = irqs.get(irq)
    if not row:
        errors.append('IRQ %d missing from probe IRQ rows' % irq)
    else:
        expected_ifaces = {netif.get(b) for b in legacy if netif.get(b)}
        got = set(row['actions'])
        print('PB005_SUMMARY shared_irq=%d chip=%s hwirq=%s names=%d actions=[%s] sysfs_chip=%s type=%s counts=%s' % (
            irq, row['chip'], row['hwirq'], row['names'], ', '.join(row['actions']),
            row['sysfs_chip'], row['sysfs_type'], row['counts']))
        if row['chip'] != 'IO-APIC':
            errors.append('shared IRQ %d chip is %s, expected IO-APIC' % (irq, row['chip']))
        if row['names'] < 2:
            errors.append('shared IRQ %d has %d actions, expected >=2' % (irq, row['names']))
        if expected_ifaces and not expected_ifaces.issubset(got):
            errors.append('shared IRQ actions %s do not cover interfaces %s' % (sorted(got), sorted(expected_ifaces)))
else:
    errors.append('legacy devices not routed to one shared positive IRQ: %s' % routed)

for bdf in msix:
    d = pci[bdf]
    caps = d['caps'].split(';')
    cap = [c for c in caps if c.startswith('MSIX(')][0]
    size = int(re.search(r'size=(\d+)', cap).group(1))
    en = int(re.search(r'en=(\d+)', cap).group(1))
    msi_rows = sorted((i, r) for i, r in irqs.items()
                      if (r['chip'].startswith('PCI-MSIX') or r['chip'].startswith('PCI-MSI')) and
                      any('virtio0' in a for a in r['actions']))
    print('PB005_SUMMARY msix bdf=%s sysfs_irq=%s intx_disable=%s busmaster=%s cap=%s vectors=%d rows=%d' % (
        bdf, d.get('sysfs_irq'), d.get('intx_disable'), d.get('busmaster'), cap, size, len(msi_rows)))
    for irq, r in msi_rows:
        print('PB005_SUMMARY msix_row irq=%d chip=%s hwirq=%s actions=[%s] counts=%s sysfs_chip=%s type=%s' % (
            irq, r['chip'], r['hwirq'], ', '.join(r['actions']), r['counts'], r['sysfs_chip'], r['sysfs_type']))
    if en != 1:
        errors.append('%s MSI-X not enabled (%s)' % (bdf, cap))
    if len(msi_rows) != size:
        errors.append('%s MSI-X rows %d != table vectors %d' % (bdf, len(msi_rows), size))
    if d.get('intx_disable') != '1':
        errors.append('%s INTx disable bit not set while MSI-X enabled' % bdf)
    legacy_irq = int(d.get('sysfs_irq', '-1'))
    legacy_row = irqs.get(legacy_irq)
    if legacy_row and legacy_row['chip'] == 'IO-APIC':
        errors.append('%s still has active IO-APIC IRQ %d row' % (bdf, legacy_irq))
    print('PB005_SUMMARY msix legacy_intx_route=%d ioapic_row_present=%d' % (
        legacy_irq, 1 if legacy_row and legacy_row['chip'] == 'IO-APIC' else 0))

if iommu:
    print('PB005_SUMMARY iommu sysfs_entries=%s iommu_groups=%s' % (iommu.group(1), iommu.group(2)))
    if int(iommu.group(1)) != 0 or int(iommu.group(2)) != 0:
        errors.append('unexpected IOMMU entries in i440FX guest')
if iommu_dmesg:
    print('PB005_SUMMARY iommu_dmesg dmar_or_amdv=%s iommu_word=%s' % (
        iommu_dmesg.group(1), iommu_dmesg.group(2)))
    if int(iommu_dmesg.group(1)) != 0:
        errors.append('unexpected DMAR/AMD-Vi lines in guest dmesg')
for m in re.finditer(r'^PB005_IOMMU_DMESG_LINE (.*)$', text, re.M):
    print('PB005_SUMMARY iommu_dmesg_line=%s' % m.group(1))

if errors:
    for e in errors:
        print('PB005_SUMMARY FAIL %s' % e)
    sys.exit(1)
print('PB005_SUMMARY RESULT=PASS')
