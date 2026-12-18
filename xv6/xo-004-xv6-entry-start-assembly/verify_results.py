#!/usr/bin/env python3
"""Check the captured xv6 startup registers against the pinned baseline."""

from pathlib import Path
import re
import sys

OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("results")
checks = []


def check(name, condition):
    checks.append((name, bool(condition)))


def sections(text, kind):
    pattern = rf"^=== {kind} (\d+):.*?===\n(.*?)(?=^=== {kind}|\Z)"
    return {
        int(number): body
        for number, body in re.findall(pattern, text, re.M | re.S)
    }


def reg(body, name):
    match = re.search(rf"^{name}\s+(0x[0-9a-fA-F]+)\b", body, re.M)
    if not match:
        raise ValueError(f"missing register {name}")
    return int(match.group(1), 16)


entry = (OUT / "gdb-entry.log").read_text()
harts = (OUT / "gdb-harts.log").read_text()
boot = (OUT / "xv6-boot.log").read_text()
symbols = (OUT / "kernel-symbols.txt").read_text()

check("pinned xv6 commit", (OUT / "commit.txt").read_text().strip()
      == "fa2ddcb7ca87a77af579380a6eafd5aff163b44f")
sym = {
    name: int(address, 16)
    for address, name in re.findall(r"^([0-9a-f]+)\s+\w\s+(\w+)$", symbols, re.M)
}
base = sym["stack0"]
main = sym["main"]
check("stack0 and main symbols present", base > 0 and main > 0)

states = sections(entry, "CHECK")
check("ten entry/start checkpoints plus main", set(states) == set(range(11)))
check("_entry starts with sp=0", reg(states[0], "pc") == sym["_entry"]
      and reg(states[0], "sp") == 0)
check("hart0 start sp is stack0+4096", reg(states[1], "sp") == base + 4096)
check("stack0 covers eight 4096-byte slots",
      re.search(r"^\$2 = 0x8000$", states[1], re.M) is not None)
check("mstatus.MPP=S before mepc", reg(states[2], "mstatus") == 0xA00000800)
check("mepc receives main", reg(states[3], "mepc") == main)
check("satp remains zero through start", all(reg(states[i], "satp") == 0 for i in range(11)))
check("medeleg writeback is implemented subset", reg(states[5], "medeleg") == 0xBFFF)
check("mideleg writeback is implemented subset", reg(states[5], "mideleg") == 0x3666)
check("sie enables SEIE and STIE", reg(states[6], "sie") == 0x220)
check("PMP entry0 is TOR+RWX",
      reg(states[7], "pmpaddr0") == 0x3FFFFFFFFFFFFF
      and reg(states[7], "pmpcfg0") == 0xF)
check("ADUE was already set before explicit OR",
      reg(states[8], "menvcfg") == 0x2000000000000000)
check("timerinit sets STCE and mcounteren.TM",
      reg(states[9], "menvcfg") == 0xA000000000000000
      and reg(states[9], "mcounteren") == 2)
check("mret returns to main with MPP=U and MPIE=1",
      reg(states[10], "pc") == main
      and reg(states[10], "mstatus") == 0xA00000080
      and ((reg(states[10], "mstatus") >> 11) & 3) == 0
      and (reg(states[10], "mstatus") & 0x80) != 0)
check("main keeps the same C stack", reg(states[10], "sp") == base + 4080)

hart_states = sections(harts, "HART STOP")
observed = {
    reg(body, "mhartid"): reg(body, "sp")
    for body in hart_states.values()
}
check("two harts use adjacent independent stack tops",
      observed == {0: base + 4096, 1: base + 8192})
check("unmodified baseline boots and reads README",
      "xv6 kernel is booting" in boot and "init: starting sh" in boot
      and "README" in boot)

for name, passed in checks:
    print(f"{'PASS' if passed else 'FAIL'}  {name}")

failed = [name for name, passed in checks if not passed]
if failed:
    raise SystemExit(f"{len(failed)} of {len(checks)} checks failed")
print(f"ALL {len(checks)} CHECKS PASSED")
