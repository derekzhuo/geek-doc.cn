#!/usr/bin/env python3
"""PB-007 term-to-instance decoder.

Reads the guest serial capture and QEMU pci_cfg_* trace, maps every PCIe
topology term to a concrete BDF/instance in the captured tree, writes an
annotated term list and prints a concise summary to stdout.
"""
import difflib
import os
import re
import sys

if len(sys.argv) < 3:
    print('usage: decode_terms.py <guest-serial.log> <qemu.trace> [annotated-out]', file=sys.stderr)
    sys.exit(2)

guest = open(sys.argv[1], encoding='utf-8', errors='replace').read()
trace = open(sys.argv[2], encoding='utf-8', errors='replace').read()
annotated_out = sys.argv[3] if len(sys.argv) > 3 else None

cfg_re = re.compile(
    r'^PB007_CFG bdf=(?P<bdf>[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-9]) '
    r'vendor=(?P<vid>[0-9a-f]{4}) device=(?P<did>[0-9a-f]{4}) '
    r'class=(?P<class>[0-9a-f]{6}) header_type=(?P<hdr>0x[0-9a-f]{2}) '
    r'cap_ptr=(?P<cap>0x[0-9a-f]{2}) cmd=(?P<cmd>0x[0-9a-f]{4}) '
    r'status=(?P<sts>0x[0-9a-f]{4}) bar0=(?P<bar0>0x[0-9a-f]{8}) '
    r'sec_bus=(?P<sec>0x[0-9a-f]{2}) sub_bus=(?P<sub>0x[0-9a-f]{2})',
    re.M)

devices = {m.group('bdf'): m.groupdict() for m in cfg_re.finditer(guest)}
lines = guest.splitlines()

# lspci -D -nn single-line device descriptions
name_re = re.compile(r'^([0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-9]) (.+?)\s+\[[0-9a-f]{4}:[0-9a-f]{4}\]')
names = {}
for ln in lines:
    m = name_re.match(ln.strip())
    if m and m.group(1) not in names:
        names[m.group(1)] = m.group(2).strip()

# lspci -D -nnvvv Express capability type per BDF
exp_re = re.compile(r'Capabilities: \[[0-9a-f]+\] Express \(v\d\) (.+)')
express_type = {}
cur_bdf = None
in_vvv = False
for ln in lines:
    if ln.startswith('===== lspci -D -nnvvv'):
        in_vvv = True
        continue
    if in_vvv and ln.startswith('====='):
        in_vvv = False
        continue
    if not in_vvv:
        continue
    m = name_re.match(ln.strip())
    if m:
        cur_bdf = m.group(1)
        continue
    if cur_bdf:
        e = exp_re.search(ln)
        if e:
            express_type[cur_bdf] = e.group(1).strip()

# lspci -t tree
tree = []
in_tree = False
for ln in lines:
    if ln.startswith('===== PCI topology: lspci -t '):
        in_tree = True
        continue
    if in_tree and ln.startswith('====='):
        break
    if in_tree and ln.strip():
        tree.append(ln.rstrip())

# /proc/iomem ECAM window and PCI bus windows
ecam = [ln.strip() for ln in lines if 'PCI ECAM' in ln]
pci_bus_windows = [ln.strip() for ln in lines if re.search(r': PCI Bus [0-9a-f]{4}:', ln)]

# classify
roles = {
    'host_bridge': [], 'root_port': [], 'switch_upstream_port': [],
    'switch_downstream_port': [], 'pcie_to_pci_bridge': [], 'endpoint': [],
    'root_bus_integrated': [],
}
for bdf, d in sorted(devices.items()):
    cls = d['class']
    hdr = int(d['hdr'], 16)
    et = express_type.get(bdf, '')
    bus = int(bdf.split(':')[1], 16)
    if cls.startswith('0600') and hdr == 0:
        roles['host_bridge'].append(bdf)
    elif hdr == 1 and cls.startswith('0604'):
        if 'Root Port' in et:
            roles['root_port'].append(bdf)
        elif 'Upstream Port' in et:
            roles['switch_upstream_port'].append(bdf)
        elif 'Downstream Port' in et:
            roles['switch_downstream_port'].append(bdf)
        else:
            roles['pcie_to_pci_bridge'].append(bdf)
    elif hdr == 0 and bus != 0:
        roles['endpoint'].append(bdf)
    elif hdr == 0:
        roles['root_bus_integrated'].append(bdf)

# multifunction groups (same domain:bus:device, >=2 functions)
groups = {}
for bdf in devices:
    key = bdf.rsplit('.', 1)[0]
    groups.setdefault(key, []).append(bdf)
multifunction = sorted([tuple(sorted(v)) for v in groups.values() if len(v) > 1])

trace_read = len(re.findall(r'^pci_cfg_read ', trace, re.M))
trace_write = len(re.findall(r'^pci_cfg_write ', trace, re.M))
# QEMU trace prints BDF without domain (00:1c.0); normalize to 0000:00:1c.0
trace_pairs = re.findall(r'pci_cfg_(?:read|write) (\S+) ([0-9a-f]{2}:[0-9a-f]{2}\.[0-9]) ', trace)
trace_dev = {}
for dev, bdf in trace_pairs:
    trace_dev.setdefault('0000:' + bdf, dev)
trace_addrs = sorted(trace_dev)

checks = {
    'host_bridge': len(roles['host_bridge']) == 1,
    'root_port': len(roles['root_port']) == 3,
    'switch_upstream_port': len(roles['switch_upstream_port']) == 1,
    'switch_downstream_port': len(roles['switch_downstream_port']) == 2,
    'pcie_to_pci_bridge': len(roles['pcie_to_pci_bridge']) == 1,
    'endpoint': len(roles['endpoint']) >= 4,
    'root_bus_integrated': len(roles['root_bus_integrated']) >= 4,
    'multifunction': len(multifunction) >= 1,
    'ecam': len(ecam) == 1,
    'tree': len(tree) >= 8,
    'cfg_events': trace_read >= 1000,
    'cfg_bdf_match': set(trace_addrs) & set(devices) != set(),
}
result = 'PASS' if all(checks.values()) else 'FAIL'

annotated = []
annotated.append('PB007_ANNOTATED term-to-instance map (from lspci -t / lspci -D -nnvvv / sysfs config / /proc/iomem)')
annotated.append('PB007_TREE_BEGIN')
annotated.extend('PB007_TREE ' + ln for ln in tree)
annotated.append('PB007_TREE_END')
for term, bdfs in roles.items():
    for bdf in bdfs:
        d = devices[bdf]
        annotated.append('PB007_TERM %-24s bdf=%s class=%s header_type=%s express=%s name=%s' % (
            term, bdf, d['class'], d['hdr'], express_type.get(bdf, '-'), names.get(bdf, '-')))
for mf in multifunction:
    annotated.append('PB007_TERM %-24s bdfs=%s' % ('multifunction_function', ','.join(mf)))
for e in ecam:
    annotated.append('PB007_TERM %-24s %s' % ('ECAM_window', e))
for w in pci_bus_windows:
    annotated.append('PB007_TERM %-24s %s' % ('pci_bus_window', w))
if annotated_out:
    with open(annotated_out, 'w', encoding='utf-8') as f:
        f.write('\n'.join(annotated) + '\n')

print('PB007_SUMMARY devices=%d tree_lines=%d ecam=%d cfg_reads=%d cfg_writes=%d' % (
    len(devices), len(tree), len(ecam), trace_read, trace_write))
for term, bdfs in roles.items():
    print('PB007_SUMMARY %-24s count=%d bdfs=%s' % (term, len(bdfs), ','.join(bdfs)))
print('PB007_SUMMARY %-24s groups=%s' % ('multifunction_function', ';'.join('+'.join(v) for v in multifunction)))
print('PB007_SUMMARY %-24s %s' % ('ECAM_window', ecam[0] if ecam else 'NONE'))
print('PB007_SUMMARY %-24s %s' % ('cfg_access_models', ';'.join('%s=%s' % (b, trace_dev[b]) for b in sorted(trace_dev) if b in devices and trace_dev[b] != 'empty')))
for bdf in sorted(devices):
    d = devices[bdf]
    print('PB007_SUMMARY instance bdf=%s class=%s hdr=%s cap=%s express=%s name=%s' % (
        bdf, d['class'], d['hdr'], d['cap'], express_type.get(bdf, '-'), names.get(bdf, '-')))
print('PB007_SUMMARY checks=%s' % ','.join('%s=%d' % (k, int(v)) for k, v in checks.items()))
print('PB007_SUMMARY RESULT=%s' % result)
sys.exit(0 if result == 'PASS' else 1)
