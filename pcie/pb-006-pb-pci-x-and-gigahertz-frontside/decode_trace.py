#!/usr/bin/env python3
"""PB-006 decoder: cross-check guest register reads against QEMU pci_cfg_read trace.

Reads only guest-serial.log and qemu.trace (both plain text, no guest access).
A QEMU `pci_cfg_read <name> <BDF> @<offset> -> <value>` line is the device-model
response to a guest config-space read; this script correlates the last matching
trace line with each setpci probe value printed by the guest.
"""
import re
import sys
from pathlib import Path

GUEST = Path(sys.argv[1])
TRACE = Path(sys.argv[2])
guest = GUEST.read_text(encoding="utf-8", errors="replace")
trace = TRACE.read_text(encoding="utf-8", errors="replace")

errors = []
def want(cond, msg):
    if not cond:
        errors.append(msg)

# 1. Topology / capability coverage in lspci -D -nnvvv
want("PB006_GUEST_COLLECTION_BEGIN" in guest, "guest collection marker missing")
want("PB006_GUEST_COLLECTION_END" in guest, "guest collection end marker missing")
want(guest.count("LnkCap:") >= 2, "fewer than 2 LnkCap lines")
want(guest.count("LnkSta:") >= 2, "fewer than 2 LnkSta lines")
want(guest.count("DevCap:") >= 2, "fewer than 2 DevCap lines")
want("Express (v2) Endpoint" in guest, "no PCIe Endpoint Express capability")
want("Express (v2) Root Port" in guest, "no PCIe Root Port Express capability")
want("PCI Bus 0000:01" in guest, "/proc/iomem missing downstream PCI Bus 0000:01")

# 2. Extract Express capability offset for 01:00.0 and 00:1c.0 from lspci section
def cap_offset(bdf):
    # find the lspci -D -nnvvv block belonging to bdf (0000:01:00.0)
    full = "0000:" + bdf
    for m in re.finditer(r"^" + re.escape(full) + r" .*$", guest, re.M):
        tail = guest[m.end():]
        nxt = re.search(r"^\d{4}:\d{2}:\d{2}\.\d ", tail, re.M)
        block = tail[:nxt.start()] if nxt else tail
        cm = re.search(r"Capabilities: \[([0-9a-f]{2})\] Express", block)
        if cm:
            return int(cm.group(1), 16)
    return None

ep_cap = cap_offset("01:00.0")
rp_cap = cap_offset("00:1c.0")
want(ep_cap is not None, "01:00.0 Express capability offset not found")
want(rp_cap is not None, "00:1c.0 Express capability offset not found")

# 3. Parse QEMU trace (ordered chronologically)
trace_rows = []
for line in trace.splitlines():
    m = re.match(r"pci_cfg_read (\S+) ([0-9a-f]{2}:[0-9a-f]{2}\.[0-7]) @0x([0-9a-fA-F]+) -> 0x([0-9a-fA-F]+)", line)
    if m:
        trace_rows.append((m.group(1), m.group(2), int(m.group(3), 16), int(m.group(4), 16)))
want(len(trace_rows) >= 100, f"trace rows too few: {len(trace_rows)}")

def last_read(bdf, offset):
    hits = [r for r in trace_rows if r[1] == bdf and r[2] == offset]
    return hits[-1] if hits else None

def check_probe(bdf, offset, printed, label, width_bytes=4):
    val = int(printed.strip(), 16)
    hit = last_read(bdf, offset)
    if hit is None:
        errors.append(f"{label} no pci_cfg_read for {bdf} @0x{offset:x}")
        return None
    # QEMU pci_cfg_read logs the 32-bit config access value; setpci .b/.w reads
    # the low byte/word of that access, so mask before comparing.
    mask = (1 << (8 * width_bytes)) - 1
    want((hit[3] & mask) == val,
         f"{label} mismatch guest=0x{val:x} trace=0x{hit[3]:x} (masked 0x{hit[3] & mask:x}) at {bdf} @0x{offset:x}")
    print(f"PB006_SUMMARY correlate {label} bdf={bdf} @0x{offset:x} guest=0x{val:x} trace_dev={hit[0]} trace_val=0x{hit[3]:x}")
    return hit

# 4. Basic config header probe
cfg_lines = [l for l in guest.splitlines() if l.startswith("PB006_EP_CFG ")]
want(len(cfg_lines) == 6, f"expected 6 PB006_EP_CFG lines, got {len(cfg_lines)}")
for printed, off, width in zip(cfg_lines, [0x00, 0x02, 0x08, 0x34, 0x3c, 0x3d], [2, 2, 4, 1, 1, 1]):
    check_probe("01:00.0", off, printed.split(" ", 1)[1], f"ep_cfg_0x{off:x}", width)

# 5. Express capability probe (CAP_EXP + reg)
def one_line(tag):
    lines = [l for l in guest.splitlines() if l.startswith(tag + " ")]
    want(len(lines) == 1, f"expected 1 {tag} line, got {len(lines)}")
    return lines[0].split(" ", 1)[1].strip() if lines else "0"

if ep_cap is not None:
    check_probe("01:00.0", ep_cap + 0x02, one_line("PB006_EP_EXP_FLAGS"), "ep_exp_flags", 2)
    check_probe("01:00.0", ep_cap + 0x04, one_line("PB006_EP_DEVCAP"), "ep_devcap", 4)
    check_probe("01:00.0", ep_cap + 0x0c, one_line("PB006_EP_LNKCAP"), "ep_lnkcap", 4)
    check_probe("01:00.0", ep_cap + 0x12, one_line("PB006_EP_LNKSTA"), "ep_lnksta", 2)
if rp_cap is not None:
    check_probe("00:1c.0", rp_cap + 0x12, one_line("PB006_RP_LNKSTA"), "rp_lnksta", 2)

# 6. Key lspci register lines for the article
for pat, name in [
    (r"^\s*LnkCap:\s*Port #\d+, Speed .* Width x\d+", "lnkcap"),
    (r"^\s*LnkSta:\s*Speed .* Width x\d+", "lnksta"),
    (r"^\s*DevCap:\s*MaxPayload .*", "devcap"),
    (r"^\s*DevCtl2:\s*Completion Timeout: .*", "devctl2"),
]:
    hits = re.findall(pat, guest, re.M)
    want(bool(hits), f"missing {name} line in lspci -nnvvv")
    for h in hits[:4]:
        print(f"PB006_SUMMARY lspci_{name} {h.strip()}")

ep_cap_s = f"0x{ep_cap:x}" if ep_cap is not None else "none"
rp_cap_s = f"0x{rp_cap:x}" if rp_cap is not None else "none"
print(f"PB006_SUMMARY trace_rows={len(trace_rows)} ep_cap={ep_cap_s} rp_cap={rp_cap_s}")
print(f"PB006_SUMMARY RESULT={'PASS' if not errors else 'FAIL'}")
for e in errors:
    print("PB006_SUMMARY ERROR " + e, file=sys.stderr)
sys.exit(1 if errors else 0)
