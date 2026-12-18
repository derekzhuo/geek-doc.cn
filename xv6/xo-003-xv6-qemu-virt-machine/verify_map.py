#!/usr/bin/env python3
import re
import sys
from pathlib import Path

dts_path, mtree_path, symbols_path = map(Path, sys.argv[1:4])
root = dts_path.parent
checks = []


def check(name, actual, expected):
    ok = actual == expected
    checks.append(ok)
    print(f"{'PASS' if ok else 'FAIL'} {name}: actual={actual!r} expected={expected!r}")


def node_reg(text, name):
    match = re.search(re.escape(name) + r"\s*\{(.*?)\n\s*\};", text, re.S)
    if not match:
        return None
    reg = re.search(r"reg\s*=\s*<([^>]+)>", match.group(1))
    if not reg:
        return None
    values = [int(x, 16) for x in re.findall(r"0x([0-9a-fA-F]+)", reg.group(1))]
    return values


text = dts_path.read_text()
expected = {
    "memory@80000000": [0, 0x80000000, 0, 0x08000000],
    "serial@10000000": [0, 0x10000000, 0, 0x100],
    "virtio_mmio@10001000": [0, 0x10001000, 0, 0x1000],
    "plic@c000000": [0, 0x0C000000, 0, 0x600000],
    "clint@2000000": [0, 0x02000000, 0, 0x10000],
    "rtc@101000": [0, 0x00101000, 0, 0x1000],
    "test@100000": [0, 0x00100000, 0, 0x1000],
}
for name, wanted in expected.items():
    check(name, node_reg(text, name), wanted)

virtio = re.search(r"virtio_mmio@10001000\s*\{(.*?)\n\s*\};", text, re.S)
irq = re.search(r"interrupts\s*=\s*<0x([0-9a-f]+)>", virtio.group(1))
check("virtio0 interrupt", int(irq.group(1), 16), 1)
uart = re.search(r"serial@10000000\s*\{(.*?)\n\s*\};", text, re.S)
irq = re.search(r"interrupts\s*=\s*<0x([0-9a-f]+)>", uart.group(1))
check("uart interrupt", int(irq.group(1), 16), 10)

for mem, size in ((64, 0x4000000), (128, 0x8000000), (256, 0x10000000)):
    other = (root / f"virt-{mem}m.dts").read_text()
    reg = node_reg(other, "memory@80000000")
    check(f"RAM size with -m {mem}M", reg[3] if reg else None, size)

mtree = mtree_path.read_text(errors="replace")
for needle in (
    "0000000000001000-000000000000ffff",
    "0000000002000000-0000000002003fff",
    "0000000002004000-000000000200bfff",
    "000000000c000000-000000000c5fffff",
    "0000000010000000-0000000010000007",
    "0000000010001000-00000000100011ff",
    "0000000080000000-0000000087ffffff",
):
    check("info mtree contains " + needle, needle in mtree, True)

symbols = symbols_path.read_text()
entry = re.search(r"^([0-9a-f]+)\s+\w\s+_entry$", symbols, re.M)
check("kernel _entry", int(entry.group(1), 16) if entry else None, 0x80000000)

if not all(checks):
    sys.exit(1)
print(f"ALL {len(checks)} CHECKS PASSED")
