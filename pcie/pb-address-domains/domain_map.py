#!/usr/bin/env python3
"""PCI address-domain translation checks against published QEMU anchors.

Pure arithmetic verification of CF8/CFC encoding, ECAM offset decoding,
Type 1 bridge window decoding and processor/memory/PCI domain alignment.
No hardware access; all expected values come from previously published
QEMU 8.2.2 / TCG logs (PB-002, PB-003, PB-004, PB-010).
"""
import sys

PASS = 0
FAIL = 0


def fmt(v):
    return f"{v:#x}" if isinstance(v, int) else "(" + ", ".join(f"{x:#x}" for x in v) + ")"


def check(name, got, want):
    global PASS, FAIL
    if got == want:
        PASS += 1
        print(f"PASS {name}: got={fmt(got)} want={fmt(want)}")
    else:
        FAIL += 1
        print(f"FAIL {name}: got={fmt(got)} want={fmt(want)}")


def cf8(bus, dev, fn, reg):
    assert 0 <= bus <= 255 and 0 <= dev <= 31 and 0 <= fn <= 7
    assert 0 <= reg <= 63
    return 0x80000000 | (bus << 16) | (dev << 11) | (fn << 8) | (reg << 2)


def ecam(base, bus, dev, fn, off):
    return base + (bus << 20) + (dev << 15) + (fn << 12) + off


def io_window(base_byte, limit_byte, upper16_base=0, upper16_limit=0):
    base = (upper16_base << 16) | ((base_byte & 0xF0) << 8)
    limit = (upper16_limit << 16) | ((limit_byte & 0xF0) << 8) | 0xFFF
    return base, limit


def mem_window(base16, limit16, upper32_base=0, upper32_limit=0):
    base = (upper32_base << 32) | ((base16 & 0xFFF0) << 16)
    limit = (upper32_limit << 32) | ((limit16 & 0xFFF0) << 16) | 0xFFFFF
    return base, limit


def pf_window(raw_base16, raw_limit16, type_bits, upper32_base=0, upper32_limit=0):
    assert (raw_base16 & 0xF) == type_bits and (raw_limit16 & 0xF) == type_bits
    return mem_window(raw_base16, raw_limit16, upper32_base, upper32_limit)


print("== 1. CF8/CFC config-address latch (PB-004 i440FX anchors) ==")
check("VGA 00:02.0 reg0", cf8(0x00, 0x02, 0, 0), 0x80001000)
check("edu A 01:02.0 reg0", cf8(0x01, 0x02, 0, 0), 0x80011000)
check("edu A 01:02.0 reg1", cf8(0x01, 0x02, 0, 1), 0x80011004)
check("edu B 02:01.0 reg0", cf8(0x02, 0x01, 0, 0), 0x80020800)

print("== 2. ECAM address from MCFG base 0xb0000000 (PB-010 q35 anchors) ==")
ECAM_BASE = 0xB0000000
check("MCH 00:00.0 +0x60", ecam(ECAM_BASE, 0, 0, 0, 0x60), 0xB0000060)
check("00:01.0 +0x10", ecam(ECAM_BASE, 0, 1, 0, 0x10), 0xB0008010)
check("00:02.0 +0x10 (PB-010 example)", ecam(ECAM_BASE, 0, 2, 0, 0x10), 0xB0010010)
check("01:00.0 +0x10", ecam(ECAM_BASE, 1, 0, 0, 0x10), 0xB0100010)
check("01:02.0 +0x00", ecam(ECAM_BASE, 1, 2, 0, 0x00), 0xB0110000)
check("02:01.0 +0x00", ecam(ECAM_BASE, 2, 1, 0, 0x00), 0xB0208000)
check("ECAM window end (bus ff, dev 1f, fn 7, 0xfff)",
      ecam(ECAM_BASE, 0xFF, 0x1F, 7, 0xFFF), 0xBFFFFFFF)
check("ECAM window size", ecam(ECAM_BASE, 0xFF, 0x1F, 7, 0xFFF) - ECAM_BASE + 1, 0x10000000)

print("== 3. Type 1 bridge windows (PB-002 raw dword anchors) ==")
check("primary bridge 0x1c io base/limit", io_window(0xC0, 0xC0), (0xC000, 0xCFFF))
check("primary bridge 0x20 mem base/limit", mem_window(0xFE60, 0xFE90), (0xFE600000, 0xFE9FFFFF))
check("primary bridge 0x24 pf base/limit", pf_window(0xFE01, 0xFE11, 0x1), (0xFE000000, 0xFE1FFFFF))
check("secondary bridge 0x20 mem base/limit", mem_window(0xFE60, 0xFE70), (0xFE600000, 0xFE7FFFFF))
check("secondary bridge 0x24 pf base/limit", pf_window(0xFE01, 0xFE11, 0x1), (0xFE000000, 0xFE1FFFFF))

print("== 4. Processor / memory / PCI bus domain identity (PB-003 BAR anchors) ==")
ROOT_MEM = (0x40000000, 0xFEBFFFFF)
ROOT_IO = (0x0000, 0xFFFF)
BAR_CASES = [
    ("02:02.0 BAR4 PF", 0xFE000000, 0xFE003FFF, "mem"),
    ("02:02.0 BAR2 IO", 0xC000, 0xC07F, "io"),
    ("00:02.0 BAR0 PF", 0xFD000000, 0xFDFFFFFF, "mem"),
    ("02:02.0 BAR1 MEM", 0xFE700000, 0xFE700FFF, "mem"),
]
for label, start, end, space in BAR_CASES:
    lo, hi = ROOT_IO if space == "io" else ROOT_MEM
    inside = lo <= start and end <= hi
    check(f"{label} inside root {space} window", int(inside), 1)
    if space == "io":
        check(f"{label} absent from /proc/iomem", int(not (ROOT_MEM[0] <= start <= ROOT_MEM[1])), 1)

print("== 5. Domain-boundary crossing checks ==")
# Forward MMIO: CPU physical address -> root memory window -> bridge PF window -> endpoint BAR
cpu_pa = 0xFE000004
pf_lo, pf_hi = pf_window(0xFE01, 0xFE11, 0x1)
check("forward MMIO hits root window", int(ROOT_MEM[0] <= cpu_pa <= ROOT_MEM[1]), 1)
check("forward MMIO hits both bridge PF windows", int(pf_lo <= cpu_pa <= pf_hi), 1)
check("forward MMIO hits 02:02.0 BAR4", int(0xFE000000 <= cpu_pa <= 0xFE003FFF), 1)
# Reverse DMA: endpoint writes to host RAM (PCI bus domain address == system RAM PA on x86 1:1)
ram_pa = 0x00100000
check("reverse DMA target outside PCI MMIO window", int(not (ROOT_MEM[0] <= ram_pa <= ROOT_MEM[1])), 1)
check("reverse DMA target inside System RAM", int(0x00000000 <= ram_pa <= 0x3FFD9FFF), 1)

print(f"RESULT={'PASS' if FAIL == 0 else 'FAIL'} ({PASS}/{PASS + FAIL})")
sys.exit(0 if FAIL == 0 else 1)
