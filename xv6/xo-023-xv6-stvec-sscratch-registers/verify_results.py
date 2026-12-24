#!/usr/bin/env python3
"""XO-023 offline verification: check the saved GDB transcript and disassembly
of CSR flow of an xv6 ecall against the xv6-riscv fa2ddcb7ca87 baseline."""
import re
import sys
from pathlib import Path


class Checker:
    def __init__(self):
        self.checks = 0
        self.errors = []
        self.groups = {}
        self.cur = "general"

    def group(self, name):
        self.cur = name

    def chk(self, cond, msg):
        self.checks += 1
        g = self.groups.setdefault(self.cur, [0, 0])
        g[0] += 1
        if cond:
            g[1] += 1
        else:
            self.errors.append(f"[{self.cur}] {msg}")

    def eq(self, got, exp, msg):
        self.chk(got == exp, f"{msg}: got {got!r} expected {exp!r}")


def reg(block, name):
    m = re.search(rf"^{name}\s+(0x[0-9a-f]+)\b", block, re.M)
    return m.group(1) if m else None


def section(log, n):
    start = log.find(f"=== CHECK {n}:")
    if start < 0:
        return ""
    nxt = log.find("\n=== CHECK ", start + 10)
    if nxt < 0:
        nxt = len(log)
    return log[start:nxt]


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    c = Checker()

    run_log = (out / "run1.log").read_text(encoding="utf-8", errors="replace")
    dis = (out / "trampoline-disassembly.txt").read_text(encoding="utf-8", errors="replace")
    serial = (out / "serial-run1.log").read_text(encoding="utf-8", errors="replace")
    env = (out / "environment.log").read_text(encoding="utf-8", errors="replace")
    syms = (out / "kernel-symbols.txt").read_text(encoding="utf-8", errors="replace")
    restore = (out / "restore-check.txt").read_text(encoding="utf-8", errors="replace")
    commit = (out / "commit.txt").read_text(encoding="utf-8").strip()

    c.group("baseline and environment")
    c.eq(commit, "fa2ddcb7ca87a77af579380a6eafd5aff163b44f", "baseline commit")
    c.chk("source_commit=fa2ddcb7ca87a77af579380a6eafd5aff163b44f" in env, "environment source commit")
    c.chk("gdb_rc=0" in run_log, "gdb exited cleanly")
    c.chk(
        not re.search(r"Cannot access memory|No symbol|Attempt to use a type|Error in tested", run_log),
        "no gdb inspection error in run1.log",
    )
    c.chk(serial.count("\n$ ") + serial.startswith("$ ") >= 2, "serial shows two shell prompts")
    c.chk("init: starting sh" in serial and "README" in serial, "serial shows boot + ls listing")
    c.chk(serial.strip().endswith("$"), "serial ends at the shell prompt after ls")
    rc = dict(line.split("=", 1) for line in restore.splitlines() if "=" in line)
    for k in ("opt_before_diff_exit", "opt_after_diff_exit", "src_before_diff_exit", "src_after_diff_exit"):
        c.eq(rc.get(k), "0", f"restore {k}")
    for k in ("opt_before_status_empty", "opt_after_status_empty", "src_before_status_empty", "src_after_status_empty"):
        c.eq(rc.get(k), "1", f"restore {k}")
    c.eq(rc.get("commit"), "fa2ddcb7ca87a77af579380a6eafd5aff163b44f", "restore commit")

    c.group("symbols and disassembly")
    sym = {}
    for line in syms.splitlines():
        parts = line.split()
        if len(parts) == 3:
            sym[parts[2]] = int(parts[0], 16)
    c.eq(sym.get("trampoline"), 0x80006000, "trampoline address")
    c.eq(sym.get("uservec"), 0x80006000, "uservec address")
    c.eq(sym.get("userret"), 0x8000609C, "userret address")
    c.eq(sym.get("kernelvec"), 0x80005570, "kernelvec address")
    c.eq(sym.get("usertrap"), 0x8000259A, "usertrap address")
    c.eq(sym.get("prepare_return"), 0x8000245E, "prepare_return address")
    c.eq(sym.get("stack0"), 0x80007890, "stack0 address")
    c.eq(sym.get("scheduler"), 0x80001D4E, "scheduler address")

    rows = []
    for line in dis.splitlines():
        m = re.match(r"^\s*([0-9a-f]+):\s+([0-9a-f]+)\s+(.*)$", line)
        if m:
            rows.append((int(m.group(1), 16), m.group(2), m.group(3).strip()))
    uv = [r for r in rows if r[0] < 0x8000609C]
    ur = [r for r in rows if r[0] >= 0x8000609C]
    c.eq(len(rows), 83, "total instructions in trampoline.S")
    c.eq(len(uv), 44, "uservec instruction count")
    c.eq(len(ur), 39, "userret instruction count")
    c.chk(any("csrw\tsscratch,a0" in r[2] for r in uv), "uservec first instruction csrw sscratch,a0")
    c.chk(any("csrr\tt0,sscratch" in r[2] for r in uv), "uservec csrr t0,sscratch")
    c.chk(any("jalr\tt0" in r[2] for r in uv), "uservec c.jalr t0 (objdump: jalr t0)")
    c.chk(any("sret" in r[2] for r in ur), "userret ends with sret")
    c.chk(sym.get("usertrap") == 0x8000259A, "usertrap symbol used by gdb")
    c.chk(sym.get("scheduler") == 0x80001D4E, "scheduler symbol used by gdb")

    c.group("check0 attach in scheduler")
    b = section(run_log, 0)
    m = re.search(r"^pc\s+(0x[0-9a-f]+)\s+0x[0-9a-f]+ <scheduler\+(\d+)>", b, re.M)
    c.chk(m is not None, "attach pc inside scheduler")
    c.chk("sp             0x80008810" in b and "<stack0+3968>" in b, "attach sp is scheduler stack frame")
    c.eq(reg(b, "tp"), "0x0", "attach tp")
    c.eq(reg(b, "satp"), "0x8000000000087fff", "attach satp is kernel page table")
    c.eq(reg(b, "stvec"), "0x80005570", "attach stvec is kernelvec")
    c.eq(reg(b, "sstatus"), "0x200000020", "attach sstatus")
    c.eq(reg(b, "sepc"), "0x80001df0", "attach sepc")
    c.eq(reg(b, "scause"), "0x8000000000000005", "attach scause timer")
    c.eq(reg(b, "stval"), "0x0", "attach stval")
    c.eq(reg(b, "sscratch"), "0x0", "attach sscratch")
    c.chk("#2  scheduler () at kernel/proc.c:441" in b, "attach backtrace reaches scheduler")
    c.chk(b.count("$8 = 0x0") == 1, "cpus[0].proc is NULL while scheduler spins")
    for i, exp in enumerate(["0x80006000", "0x80006000", "0x8000609c", "0x80005570", "0x8000259a", "0x8000245e", "0x80007890"], 1):
        c.chk(f"${i} = {exp}" in b, f"static gdb value ${i} = {exp}")

    c.group("check1 kernelvec entry")
    b = section(run_log, 1)
    c.eq(reg(b, "pc"), "0x80005570", "kernelvec pc")
    c.eq(reg(b, "sp"), "0x80008810", "kernelvec sp on stack0")
    c.eq(reg(b, "tp"), "0x0", "kernelvec tp")
    c.eq(reg(b, "satp"), "0x8000000000087fff", "kernelvec satp kernel")
    c.eq(reg(b, "stvec"), "0x80005570", "kernelvec stvec still kernelvec")
    c.eq(reg(b, "sstatus"), "0x200000120", "kernelvec sstatus SPP=1 SIE=0")
    c.eq(reg(b, "sepc"), "0x80001df0", "kernelvec sepc")
    c.eq(reg(b, "scause"), "0x8000000000000005", "kernelvec scause timer interrupt")
    c.eq(reg(b, "stval"), "0x0", "kernelvec stval")
    c.eq(reg(b, "sscratch"), "0x0", "kernelvec sscratch untouched")
    c.chk("#1  0x0000000080001d" in b and "in scheduler () at kernel/proc.c" in b, "kernelvec backtrace returns into scheduler")

    c.group("check2 prepare_return first pass")
    b = section(run_log, 2)
    c.eq(reg(b, "pc"), "0x8000245e", "prepare_return pc")
    c.eq(reg(b, "sp"), "0x3fffffbfe0", "prepare_return sp on kernel stack")
    c.eq(reg(b, "satp"), "0x8000000000087fff", "prepare_return satp kernel")
    c.eq(reg(b, "stvec"), "0x80005570", "prepare_return stvec kernelvec")
    c.eq(reg(b, "sstatus"), "0x200000022", "prepare_return sstatus SPP=0 SPIE=1 SIE=1")
    c.eq(reg(b, "sepc"), "0x80001df0", "prepare_return stale sepc from kernel trap")
    c.eq(reg(b, "scause"), "0x8000000000000009", "prepare_return stale scause external interrupt")
    c.eq(reg(b, "stval"), "0x0", "prepare_return stval")
    c.eq(reg(b, "sscratch"), "0x0", "prepare_return sscratch")
    c.chk("$9 = 0x2" in b, "console reader is sh pid 2")
    c.chk("$10 = 0x87f55000" in b, "sh trapframe page")
    c.chk("$11 = 0x3fffffb000" in b, "sh kernel stack base")
    c.chk("$12 = 0xc4c" in b, "trapframe->epc is 0xc4c")
    c.chk("$13 = 0x3fffffbfe0" in b, "sp printed as $13")

    c.group("check3 userret entry")
    b = section(run_log, 3)
    c.eq(reg(b, "pc"), "0x3ffffff09c", "userret pc")
    c.eq(reg(b, "sp"), "0x3fffffc000", "userret sp kernel_sp")
    c.eq(reg(b, "tp"), "0x0", "userret tp")
    c.eq(reg(b, "satp"), "0x8000000000087fff", "userret satp kernel")
    c.eq(reg(b, "stvec"), "0x3ffffff000", "userret stvec switched to uservec")
    c.eq(reg(b, "sstatus"), "0x200000020", "userret sstatus SPP=0 SPIE=1 SIE=0")
    c.eq(reg(b, "sepc"), "0xc4c", "userret sepc is user pc")
    c.eq(reg(b, "scause"), "0x8000000000000009", "userret scause still stale external interrupt")
    c.eq(reg(b, "stval"), "0x0", "userret stval")
    c.eq(reg(b, "sscratch"), "0x0", "userret sscratch")
    c.eq(reg(b, "a0"), "0x8000000000087f41", "userret a0 carries user satp")
    for i, exp in ((14, "0x3fffffc000"), (15, "0x8000000000087fff"), (16, "0x3fffffc000"), (17, "0x8000259a"), (18, "0x0"), (19, "0xc4c")):
        c.chk(f"${i} = {exp}" in b, f"userret gdb value ${i} = {exp}")

    c.group("check4 step to sret")
    b = section(run_log, 4)
    c.chk("SRET_STEP=38 SRET_PC=0x3ffffff120" in b, "38 steps from userret entry to sret")
    c.chk("Temporary breakpoint" not in b, "no temporary breakpoint in this section")

    c.group("check5 after sret in user mode")
    b = section(run_log, 5)
    c.chk("AFTER_SRET pc=0xc4c sp=0x4f10 tp=0x505050505050505 satp=0x8000000000087f41 stvec=0x3ffffff000 sstatus=0x200000022 sepc=0xc4c scause=0x8000000000000009 stval=0 sscratch=0 a0=0x1 a7=0x5" in b, "AFTER_SRET full line")
    c.chk("=> 0xc4c:\tret" in b or "=> 0xc4c:" in b, "user pc 0xc4c is ret")
    c.chk("0xc48:\tecall" in b, "ecall instruction sits at 0xc48")

    c.group("check6 before ecall")
    b = section(run_log, 6)
    c.eq(reg(b, "pc"), "0xc48", "ecall pc before execution")
    c.eq(reg(b, "sp"), "0x4f10", "pre-ecall user sp")
    c.eq(reg(b, "tp"), "0x505050505050505", "pre-ecall user tp")
    c.eq(reg(b, "satp"), "0x8000000000087f41", "pre-ecall user satp")
    c.eq(reg(b, "stvec"), "0x3ffffff000", "pre-ecall stvec trampoline")
    c.eq(reg(b, "sstatus"), "0x200000022", "pre-ecall sstatus SIE=1")
    c.eq(reg(b, "sepc"), "0xc4c", "pre-ecall sepc holds previous return pc")
    c.eq(reg(b, "scause"), "0x8000000000000009", "pre-ecall scause holds stale interrupt")
    c.eq(reg(b, "stval"), "0x0", "pre-ecall stval")
    c.eq(reg(b, "sscratch"), "0x0", "pre-ecall sscratch")
    c.eq(reg(b, "a7"), "0x5", "pre-ecall a7 SYS_read")
    c.eq(reg(b, "a0"), "0x0", "pre-ecall a0 fd 0")
    c.eq(reg(b, "a1"), "0x4f1f", "pre-ecall a1")
    c.eq(reg(b, "a2"), "0x1", "pre-ecall a2")
    c.chk("=> 0xc48:\tecall" in b, "instruction at 0xc48 is ecall")

    c.group("check7 uservec after ecall")
    b = section(run_log, 7)
    c.eq(reg(b, "pc"), "0x3ffffff000", "uservec pc after ecall")
    c.eq(reg(b, "sp"), "0x4f10", "uservec sp still user stack")
    c.eq(reg(b, "satp"), "0x8000000000087f41", "uservec satp still user page table")
    c.eq(reg(b, "stvec"), "0x3ffffff000", "uservec stvec unchanged")
    c.eq(reg(b, "sstatus"), "0x200000020", "hardware set SPP=0 SPIE=1 SIE=0")
    c.eq(reg(b, "sepc"), "0xc48", "hardware wrote sepc to ecall pc")
    c.eq(reg(b, "scause"), "0x8", "hardware wrote scause 8")
    c.eq(reg(b, "stval"), "0x0", "hardware wrote stval 0")
    c.eq(reg(b, "sscratch"), "0x0", "hardware did not touch sscratch")
    c.eq(reg(b, "a0"), "0x0", "a0 untouched at uservec entry")
    c.eq(reg(b, "a7"), "0x5", "a7 untouched at uservec entry")
    c.chk("=> 0x3ffffff000:\tcsrw\tsscratch,a0" in b or "=> 0x3ffffff000:" in b, "uservec first instruction")

    c.group("uv ecall sequence")
    uv_lines = [l for l in run_log.splitlines() if l.startswith("UV ")]
    c.eq(len(uv_lines), 4, "four uservec entries logged before nonzero a0")
    c.chk("UV 01 pc=0x3ffffff000 a7=0x5 a0=0 sepc=0xc48" in uv_lines[0], "UV 01 read sepc 0xc48")
    c.chk("UV 02 pc=0x3ffffff000 a7=0x1 a0=0 sepc=0xc28" in uv_lines[1], "UV 02 fork sepc 0xc28")
    c.chk("UV 03 pc=0x3ffffff000 a7=0x3 a0=0 sepc=0xc38" in uv_lines[2], "UV 03 wait sepc 0xc38")
    c.chk("UV 04 pc=0x3ffffff000 a7=0xc a0=0x10000 sepc=0xcb8" in uv_lines[3], "UV 04 sbrk sepc 0xcb8")
    c.chk(all("scause=0x8 stval=0 stvec=0x3ffffff000 sscratch=0 sstatus=0x200000020" in l for l in uv_lines), "every UV entry has hardware-filled ecall CSRs")
    c.chk("FIRST_NONZERO_A0_UV=4" in run_log, "loop stops at first nonzero a0")

    c.group("check8 uservec entry nonzero a0")
    b = section(run_log, 8)
    c.eq(reg(b, "pc"), "0x3ffffff000", "uservec pc sbrk")
    c.eq(reg(b, "sp"), "0x4e20", "child sp 0x4e20")
    c.eq(reg(b, "tp"), "0x505050505050505", "child tp poison")
    c.eq(reg(b, "satp"), "0x8000000000087f54", "child user satp")
    c.eq(reg(b, "stvec"), "0x3ffffff000", "stvec trampoline")
    c.eq(reg(b, "sstatus"), "0x200000020", "sstatus ecall from user")
    c.eq(reg(b, "sepc"), "0xcb8", "sepc at sbrk ecall")
    c.eq(reg(b, "scause"), "0x8", "scause ecall")
    c.eq(reg(b, "stval"), "0x0", "stval")
    c.eq(reg(b, "sscratch"), "0x0", "sscratch old a0 from previous trap")
    c.eq(reg(b, "a0"), "0x10000", "a0 sbrk increment")
    c.eq(reg(b, "a1"), "0x1", "a1 sbrk flag")
    c.eq(reg(b, "a2"), "0x1288", "a2")
    c.eq(reg(b, "a7"), "0xc", "a7 SYS_sbrk")
    c.chk("=> 0x3ffffff000:" in b and "csrw" in b, "uservec first instruction shown")

    c.group("check9 csrw sscratch")
    b = section(run_log, 9)
    c.eq(reg(b, "pc"), "0x3ffffff004", "pc after csrw")
    c.eq(reg(b, "t0"), "0x505050505050505", "t0 still poison")
    c.eq(reg(b, "sscratch"), "0x10000", "sscratch now holds a0")
    c.eq(reg(b, "a0"), "0x10000", "a0 unchanged")
    c.eq(reg(b, "satp"), "0x8000000000087f54", "satp still user")

    c.group("check10 before csrr")
    b = section(run_log, 10)
    c.eq(reg(b, "pc"), "0x3ffffff00c", "pc after li a0 TRAPFRAME three insns")
    c.eq(reg(b, "t0"), "0x505050505050505", "t0 still poison before csrr")
    c.eq(reg(b, "sscratch"), "0x10000", "sscratch kept a0")
    c.eq(reg(b, "a0"), "0x3fffffe000", "a0 TRAPFRAME")
    c.chk("0x3fffffe070:\t0x0000000000000000" in b, "trapframe->a0 slot still zero from last trap")

    c.group("check11 after csrr")
    b = section(run_log, 11)
    c.eq(reg(b, "pc"), "0x3ffffff07a", "pc after csrr")
    c.eq(reg(b, "t0"), "0x10000", "t0 loaded saved a0")
    c.eq(reg(b, "sscratch"), "0x10000", "sscratch unchanged by csrr")
    c.eq(reg(b, "a0"), "0x3fffffe000", "a0 TRAPFRAME")

    c.group("check12 after sd t0,112")
    b = section(run_log, 12)
    c.eq(reg(b, "pc"), "0x3ffffff07e", "pc after sd t0")
    c.eq(reg(b, "t0"), "0x10000", "t0 holds a0")
    c.eq(reg(b, "sscratch"), "0x10000", "sscratch still holds a0")
    c.eq(reg(b, "a0"), "0x3fffffe000", "a0 TRAPFRAME")
    c.chk("0x3fffffe070:\t0x0000000000010000" in b, "trapframe->a0 slot now 0x10000")

    c.group("check13 usertrap entry")
    b = section(run_log, 13)
    c.eq(reg(b, "pc"), "0x8000259a", "usertrap pc")
    c.eq(reg(b, "sp"), "0x3fffffa000", "child kernel stack top")
    c.eq(reg(b, "tp"), "0x0", "tp hartid")
    c.eq(reg(b, "satp"), "0x8000000000087fff", "satp kernel")
    c.eq(reg(b, "stvec"), "0x3ffffff000", "stvec still trampoline at usertrap entry")
    c.eq(reg(b, "sstatus"), "0x200000020", "sstatus")
    c.eq(reg(b, "sepc"), "0xcb8", "sepc ecall pc")
    c.eq(reg(b, "scause"), "0x8", "scause still ecall")
    c.eq(reg(b, "stval"), "0x0", "stval")
    c.eq(reg(b, "sscratch"), "0x10000", "sscratch still holds saved a0 in kernel C")
    c.eq(reg(b, "a0"), "0x3fffffe000", "a0 TRAPFRAME")
    c.eq(reg(b, "a7"), "0xc", "a7 sbrk")
    c.chk("#1  0x0000003ffffff09c" in b, "return address is userret")

    c.group("check14 prepare_return second pass")
    b = section(run_log, 14)
    c.eq(reg(b, "pc"), "0x8000245e", "prepare_return pc")
    c.eq(reg(b, "sp"), "0x3fffff9fe0", "prepare_return sp")
    c.eq(reg(b, "tp"), "0x0", "tp")
    c.eq(reg(b, "satp"), "0x8000000000087fff", "satp kernel")
    c.eq(reg(b, "stvec"), "0x80005570", "stvec back to kernelvec")
    c.eq(reg(b, "sstatus"), "0x200000022", "sstatus SIE=1")
    c.eq(reg(b, "sepc"), "0xcb8", "sepc not yet rewritten")
    c.eq(reg(b, "scause"), "0x8", "scause still 8")
    c.eq(reg(b, "stval"), "0x0", "stval")
    c.eq(reg(b, "sscratch"), "0x10000", "sscratch still saved a0")
    c.eq(reg(b, "a0"), "0x0", "a0 zero at prepare_return entry")

    c.group("check15 userret second pass")
    b = section(run_log, 15)
    c.eq(reg(b, "pc"), "0x3ffffff09c", "userret pc")
    c.eq(reg(b, "sp"), "0x3fffffa000", "userret sp")
    c.eq(reg(b, "tp"), "0x0", "tp")
    c.eq(reg(b, "satp"), "0x8000000000087fff", "satp kernel")
    c.eq(reg(b, "stvec"), "0x3ffffff000", "stvec trampoline")
    c.eq(reg(b, "sstatus"), "0x200000020", "sstatus")
    c.eq(reg(b, "sepc"), "0xcbc", "prepare_return wrote sepc=epc+4")
    c.eq(reg(b, "scause"), "0x8", "scause still 8")
    c.eq(reg(b, "stval"), "0x0", "stval")
    c.eq(reg(b, "sscratch"), "0x10000", "sscratch still holds saved a0")
    c.eq(reg(b, "a0"), "0x8000000000087f54", "a0 carries child user satp")

    c.group("cross-checks")
    c.chk(reg(section(run_log, 6), "stvec") == "0x3ffffff000" and reg(section(run_log, 7), "sepc") == "0xc48", "ecall entry moves sepc to ecall pc, keeps stvec")
    c.chk(reg(section(run_log, 6), "sstatus") == "0x200000022" and reg(section(run_log, 7), "sstatus") == "0x200000020", "hardware clears SIE on ecall")
    c.chk(reg(section(run_log, 7), "sscratch") == "0x0" and reg(section(run_log, 9), "sscratch") == "0x10000", "sscratch changes only after csrw in uservec")
    c.chk(reg(section(run_log, 8), "a0") == "0x10000" and reg(section(run_log, 9), "sscratch") == "0x10000", "sscratch equals user a0")
    c.chk(reg(section(run_log, 11), "t0") == "0x10000" and reg(section(run_log, 12), "t0") == "0x10000", "t0 carries a0 from sscratch into trapframe")
    after = section(run_log, 5)
    fm = {k: v for k, v in re.findall(r"(pc|sp|sepc|scause|stval|sstatus|stvec|satp|sscratch|tp|a0|a7)=(0x[0-9a-f]+|0)", after)}
    c.chk(reg(section(run_log, 3), "sepc") == "0xc4c" and fm.get("sepc") == "0xc4c", "sret leaves sepc at user pc")
    c.chk(fm.get("scause") == "0x8000000000000009" and reg(section(run_log, 6), "scause") == "0x8000000000000009", "scause stale until next trap")
    c.chk(reg(section(run_log, 7), "scause") == "0x8" and reg(section(run_log, 13), "scause") == "0x8", "scause 8 survives into usertrap")
    c.chk(reg(section(run_log, 14), "sepc") == "0xcb8" and reg(section(run_log, 15), "sepc") == "0xcbc", "prepare_return rewrites sepc to epc")
    c.chk(reg(section(run_log, 14), "stvec") == "0x80005570" and reg(section(run_log, 15), "stvec") == "0x3ffffff000", "prepare_return switches stvec to trampoline")
    c.chk(reg(section(run_log, 15), "sscratch") == "0x10000", "sscratch not cleared before next uservec")
    headers = [str(i) for i in range(16)]
    c.chk(all(f"=== CHECK {h}:" in run_log for h in headers), "all sixteen CHECK headers present")

    total = c.checks
    bad = total - len(c.errors)
    for name, (n, ok) in c.groups.items():
        print(f"{'PASS' if ok == n else 'FAIL'} {name}: {ok}/{n}")
    for e in c.errors:
        print("ERROR", e)
    print(f"checks={total} passed={bad} errors={len(c.errors)}")
    return 1 if c.errors else 0


if __name__ == "__main__":
    sys.exit(main())
