#!/usr/bin/env python3
"""XO-022 offline verification: check the saved GDB transcript and disassembly
of kernel/trampoline.S against the xv6-riscv fa2ddcb7ca87 baseline."""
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
    c.eq(sum(1 for r in uv if len(r[1]) == 4), 10, "uservec compressed instructions")
    c.eq(sum(1 for r in ur if len(r[1]) == 4), 10, "userret compressed instructions")
    c.eq(sum(len(r[1]) // 2 for r in uv), 156, "uservec byte length")
    c.eq(sum(len(r[1]) // 2 for r in ur), 136, "userret byte length")
    c.eq(sum(1 for r in uv if re.match(r"sd\s", r[2])), 31, "uservec sd count")
    c.eq(sum(1 for r in uv if re.match(r"ld\s", r[2])), 4, "uservec ld count")
    c.eq(sum(1 for r in ur if re.match(r"ld\s", r[2])), 31, "userret ld count")
    c.eq(sum(1 for r in ur if re.match(r"sd\s", r[2])), 0, "userret sd count")
    c.chk(any("csrw\tsscratch,a0" in r[2] for r in uv), "uservec first instruction csrw sscratch,a0")
    c.chk(any("csrw\tsatp,t1" in r[2] for r in uv), "uservec csrw satp,t1")
    c.chk(any("jalr\tt0" in r[2] for r in uv), "uservec c.jalr t0 (objdump: jalr t0)")
    c.chk(any("sret" in r[2] for r in ur), "userret ends with sret")
    c.chk(sum(1 for r in uv + ur if "lui\ta0,0x2000" in r[2]) == 2, "li TRAPFRAME lui appears twice")
    c.chk(sum(1 for r in uv + ur if "addiw\ta0,a0,-1" in r[2]) == 2, "li TRAPFRAME addiw appears twice")
    c.chk(sum(1 for r in uv + ur if "slli\ta0,a0,0xd" in r[2]) == 2, "li TRAPFRAME slli appears twice")
    c.chk(re.search(r"=> 0x80005570 <kernelvec>:\s+addi\s+sp,sp,-256", run_log) is not None, "gdb confirms kernelvec first instruction")

    c.group("check0 attach in scheduler")
    b = section(run_log, 0)
    m = re.search(r"^pc\s+(0x[0-9a-f]+)\s+0x[0-9a-f]+ <scheduler\+(\d+)>", b, re.M)
    c.chk(m is not None, "attach pc inside scheduler")
    c.chk("sp             0x80008810" in b and "<stack0+3968>" in b, "attach sp is scheduler stack frame")
    c.eq(reg(b, "tp"), "0x0", "attach tp")
    c.eq(reg(b, "satp"), "0x8000000000087fff", "attach satp is kernel page table")
    c.eq(reg(b, "stvec"), "0x80005570", "attach stvec is kernelvec")
    c.eq(reg(b, "sstatus"), "0x200000020", "attach sstatus")
    c.eq(reg(b, "sscratch"), "0x0", "attach sscratch")
    c.chk("#2  scheduler () at kernel/proc.c:441" in b, "attach backtrace reaches scheduler")
    c.chk(b.count("$10 = 0x0") == 1, "cpus[0].proc is NULL while scheduler spins")
    for i, exp in enumerate(["0x80006000", "0x80006000", "0x8000609c", "0x80005570", "0x8000259a", "0x8000245e", "0x80007890", "0x0", "0x9c"], 1):
        c.chk(f"${i} = {exp}" in b, f"static gdb value ${i} = {exp}")

    c.group("check1 kernelvec entry")
    b = section(run_log, 1)
    c.eq(reg(b, "pc"), "0x80005570", "kernelvec pc")
    c.eq(reg(b, "sp"), "0x80008810", "kernelvec sp on stack0")
    c.eq(reg(b, "tp"), "0x0", "kernelvec tp")
    c.eq(reg(b, "satp"), "0x8000000000087fff", "kernelvec satp kernel")
    c.eq(reg(b, "stvec"), "0x80005570", "kernelvec stvec still kernelvec")
    c.eq(reg(b, "sstatus"), "0x200000120", "kernelvec sstatus SPP=1 SIE=0")
    c.eq(reg(b, "scause"), "0x8000000000000005", "kernelvec scause timer interrupt")
    c.eq(reg(b, "stval"), "0x0", "kernelvec stval")
    c.eq(reg(b, "sscratch"), "0x0", "kernelvec sscratch")
    c.chk(re.search(r"#1\s+0x0000000080001d[0-9a-f]+ in scheduler \(\) at kernel/proc.c", b) is not None,
          "kernelvec backtrace returns into scheduler")
    m = re.search(r"^\s+(0x[0-9a-f]+) <scheduler\+\d+>:", b, re.M)
    c.chk(m is not None, "interrupted instruction lies inside scheduler")

    c.group("check2 prepare_return first pass")
    b = section(run_log, 2)
    c.eq(reg(b, "pc"), "0x8000245e", "prepare_return pc")
    c.eq(reg(b, "sp"), "0x3fffffbfe0", "prepare_return sp on kernel stack")
    c.eq(reg(b, "satp"), "0x8000000000087fff", "prepare_return satp kernel")
    c.eq(reg(b, "stvec"), "0x80005570", "prepare_return stvec kernelvec")
    c.eq(reg(b, "sstatus"), "0x200000022", "prepare_return sstatus SPP=0 SPIE=1 SIE=1")
    c.eq(reg(b, "sepc"), "0x80001df0", "prepare_return stale sepc from kernel trap")
    c.eq(reg(b, "scause"), "0x8000000000000009", "prepare_return stale scause external interrupt")
    c.chk("#1  0x000000008000264c in usertrap () at kernel/trap.c:88" in b, "prepare_return called by usertrap")
    c.chk("#2  0x0000003ffffff09c in ?? ()" in b, "usertrap returns to userret via c.jalr link")
    c.chk("pid=2 name=sh" in b, "console reader is sh pid 2")
    c.chk("$11 = 0x87f55000" in b, "sh trapframe page")
    c.chk("$12 = 0x3fffffb000" in b, "sh kernel stack base")
    c.chk("$13 = 0xc4c" in b, "trapframe->epc is 0xc4c")
    c.chk(reg(b, "sepc") == "0x80001df0" and "$13 = 0xc4c" in b, "sepc CSR differs from trapframe->epc")

    c.group("check3 userret entry")
    b = section(run_log, 3)
    c.eq(reg(b, "pc"), "0x3ffffff09c", "userret pc")
    c.eq(reg(b, "tp"), "0x0", "userret tp")
    c.eq(reg(b, "satp"), "0x8000000000087fff", "userret satp kernel")
    c.eq(reg(b, "stvec"), "0x3ffffff000", "userret stvec switched to uservec")
    c.eq(reg(b, "sstatus"), "0x200000020", "userret sstatus SPP=0 SPIE=1 SIE=0")
    c.eq(reg(b, "sepc"), "0xc4c", "userret sepc is user pc")
    c.eq(reg(b, "a0"), "0x8000000000087f41", "userret a0 carries user satp")
    c.eq(reg(b, "sscratch"), "0x0", "userret sscratch")
    for i, exp in ((14, "0x3fffffc000"), (15, "0x8000000000087fff"), (16, "0x3fffffc000"),
                   (17, "0x8000259a"), (18, "0x0"), (19, "0xc4c"), (20, "0x1")):
        c.chk(f"${i} = {exp}" in b, f"userret gdb value ${i} = {exp}")
    c.chk(reg(b, "pc") == "0x3ffffff09c" and "$14 = 0x3fffffc000" in b and "$16 = 0x3fffffc000" in b,
          "sp equals trapframe->kernel_sp")
    c.chk("$20 = 0x1" in b, "trapframe->a0 holds read return value 1")

    c.group("check4 userret instruction trace")
    b = section(run_log, 4)
    ret_lines = [l for l in b.splitlines() if l.startswith("RET ")]
    c.eq(len(ret_lines), 38, "RET trace length")
    c.chk("RET 01 pc=0x3ffffff0a0 a0=0x8000000000087f41 sp=0x3fffffc000 satp=0x8000000000087fff sstatus=0x200000020" in b, "step 1 fence.i")
    c.chk("RET 02 pc=0x3ffffff0a4" in b and "satp=0x8000000000087fff" in ret_lines[1], "step 2 still kernel satp")
    c.chk(ret_lines[2] == "RET 03 pc=0x3ffffff0a8 a0=0x8000000000087f41 sp=0x3fffffc000 satp=0x8000000000087f41 sstatus=0x200000020", "step 3 csrw satp switches to user page table")
    c.chk("RET 05 pc=0x3ffffff0b0 a0=0x2000000" in ret_lines[4], "step 5 lui a0,0x2000")
    c.chk("RET 06 pc=0x3ffffff0b2 a0=0x1ffffff" in ret_lines[5], "step 6 addiw a0,-1")
    c.chk("RET 07 pc=0x3ffffff0b4 a0=0x3fffffe000" in ret_lines[6], "step 7 slli gives TRAPFRAME")
    c.chk("RET 08 pc=0x3ffffff0b8 a0=0x3fffffe000 sp=0x3fffffc000" in ret_lines[7], "step 8 sp still kernel")
    c.chk("RET 09 pc=0x3ffffff0bc a0=0x3fffffe000 sp=0x4f10" in ret_lines[8], "step 9 ld sp switches to user sp")
    c.chk("RET 38 pc=0x3ffffff120 a0=0x1 sp=0x4f10 satp=0x8000000000087f41 sstatus=0x200000020" in ret_lines[37], "step 38 at sret with a0=1")
    c.chk("RET_STEPS=38 SRET_PC=0x3ffffff120" in b, "RET_STEPS summary")
    c.chk(all("sp=0x4f10" in l for l in ret_lines[8:]), "sp stays on user stack from step 9 on")

    c.group("check4B sret")
    i4b = run_log.find("=== CHECK 4B:")
    i5 = run_log.find("=== CHECK 5:")
    b = run_log[i4b:i5] if i4b >= 0 and i5 > i4b else ""
    c.chk("user_epc=0xc4c" in b, "user epc read from trapframe")
    c.chk("Temporary breakpoint 6 at 0xc4c" in b, "temporary breakpoint on user epc")
    c.chk("AFTER_SRET pc=0xc4c sp=0x4f10 tp=0x505050505050505 satp=0x8000000000087f41 stvec=0x3ffffff000 sstatus=0x200000022 sepc=0xc4c a0=0x1 a1=0x4f1f a7=0x5" in b, "sret lands on user epc with user state")

    c.group("check5 uservec entry")
    b = section(run_log, 5)
    c.eq(reg(b, "pc"), "0x3ffffff000", "uservec runtime pc")
    c.eq(reg(b, "sp"), "0x4f10", "uservec entry user sp")
    c.eq(reg(b, "tp"), "0x505050505050505", "uservec entry user tp poison")
    c.eq(reg(b, "satp"), "0x8000000000087f41", "uservec entry user satp")
    c.eq(reg(b, "stvec"), "0x3ffffff000", "uservec entry stvec")
    c.eq(reg(b, "sstatus"), "0x200000020", "uservec entry sstatus SPP=0 SPIE=1 SIE=0")
    c.eq(reg(b, "sepc"), "0xc48", "uservec entry sepc at ecall")
    c.eq(reg(b, "scause"), "0x8", "uservec entry scause ecall from user")
    c.eq(reg(b, "stval"), "0x0", "uservec entry stval")
    c.eq(reg(b, "sscratch"), "0x0", "uservec entry stale sscratch")
    c.eq(reg(b, "a0"), "0x0", "uservec entry a0")
    c.eq(reg(b, "a1"), "0x4f1f", "uservec entry a1")
    c.eq(reg(b, "a2"), "0x1", "uservec entry a2")
    c.eq(reg(b, "a7"), "0x5", "uservec entry a7 = SYS_read")
    c.chk(re.search(r"=> 0x3ffffff000:\s*csrw\s+sscratch,a0", b) is not None, "first instruction at uservec is csrw sscratch,a0")

    c.group("check6 uservec instruction trace")
    b = section(run_log, 6)
    vec_lines = [l for l in b.splitlines() if l.startswith("VEC ")]
    c.eq(len(vec_lines), 44, "VEC trace length")
    c.chk("VEC 01 pc=0x3ffffff004 a0=0 t0=0x505050505050505 sp=0x4f10 tp=0x505050505050505 sscratch=0 satp=0x8000000000087f41" in vec_lines[0], "step 1 csrw sscratch,a0")
    c.chk("VEC 02 pc=0x3ffffff008 a0=0x2000000" in vec_lines[1], "step 2 lui a0,0x2000")
    c.chk("VEC 03 pc=0x3ffffff00a a0=0x1ffffff" in vec_lines[2], "step 3 addiw a0,-1")
    c.chk("VEC 04 pc=0x3ffffff00c a0=0x3fffffe000" in vec_lines[3], "step 4 slli a0 -> TRAPFRAME")
    c.chk(all("a0=0x3fffffe000" in l for l in vec_lines[3:]), "a0 stays TRAPFRAME for the save block")
    c.chk(all("sp=0x4f10" in l for l in vec_lines[:36]), "sp stays user sp through 30 sd")
    c.chk(all("satp=0x8000000000087f41" in l for l in vec_lines[:41]), "satp stays user satp through 41 steps")
    c.chk("VEC 34 pc=0x3ffffff076 a0=0x3fffffe000 t0=0x505050505050505 sp=0x4f10 tp=0x505050505050505 sscratch=0 satp=0x8000000000087f41" in vec_lines[33], "step 34 after 30 sd, t0 still user garbage")
    c.chk("VEC 35 pc=0x3ffffff07a a0=0x3fffffe000 t0=0 sp=0x4f10" in vec_lines[34], "step 35 csrr t0,sscratch loads saved a0")
    c.chk("VEC 36 pc=0x3ffffff07e a0=0x3fffffe000 t0=0" in vec_lines[35], "step 36 sd t0,112(a0) writes trapframe->a0")
    c.chk("VEC 37 pc=0x3ffffff082 a0=0x3fffffe000 t0=0 sp=0x3fffffc000" in vec_lines[36], "step 37 ld sp,8(a0) switches to kernel stack")
    c.chk("VEC 38 pc=0x3ffffff086 a0=0x3fffffe000 t0=0 sp=0x3fffffc000 tp=0" in vec_lines[37], "step 38 ld tp,32(a0) sets hartid 0")
    c.chk("VEC 39 pc=0x3ffffff08a a0=0x3fffffe000 t0=0x8000259a sp=0x3fffffc000 tp=0" in vec_lines[38], "step 39 ld t0,16(a0) loads usertrap")
    c.chk("VEC 41 pc=0x3ffffff092 a0=0x3fffffe000 t0=0x8000259a sp=0x3fffffc000 tp=0 sscratch=0 satp=0x8000000000087f41" in vec_lines[40], "step 41 sfence.vma before satp switch")
    c.chk("VEC 42 pc=0x3ffffff096 a0=0x3fffffe000 t0=0x8000259a sp=0x3fffffc000 tp=0 sscratch=0 satp=0x8000000000087fff" in vec_lines[41], "step 42 csrw satp,t1 switches to kernel page table")
    c.chk("VEC 43 pc=0x3ffffff09a a0=0x3fffffe000 t0=0x8000259a sp=0x3fffffc000 tp=0 sscratch=0 satp=0x8000000000087fff" in vec_lines[42], "step 43 at c.jalr t0")
    c.chk("VEC 44 pc=0x8000259a a0=0x3fffffe000 t0=0x8000259a sp=0x3fffffc000 tp=0 sscratch=0 satp=0x8000000000087fff" in vec_lines[43], "step 44 lands on usertrap")
    c.chk("VEC_STEPS=44 ENTER_USERTRAP_PC=0x8000259a" in b, "VEC_STEPS summary")

    c.group("check7 usertrap entry")
    b = section(run_log, 7)
    c.eq(reg(b, "pc"), "0x8000259a", "usertrap pc")
    c.eq(reg(b, "sp"), "0x3fffffc000", "usertrap sp equals kernel_sp")
    c.eq(reg(b, "tp"), "0x0", "usertrap tp is hartid 0")
    c.eq(reg(b, "satp"), "0x8000000000087fff", "usertrap satp kernel")
    c.eq(reg(b, "stvec"), "0x3ffffff000", "usertrap entry stvec still uservec")
    c.eq(reg(b, "sstatus"), "0x200000020", "usertrap entry sstatus")
    c.eq(reg(b, "sepc"), "0xc48", "usertrap sepc")
    c.eq(reg(b, "scause"), "0x8", "usertrap scause")
    c.eq(reg(b, "a0"), "0x3fffffe000", "usertrap entry a0 is TRAPFRAME")
    c.eq(reg(b, "a1"), "0x4f1f", "usertrap entry a1")
    c.eq(reg(b, "a7"), "0x5", "usertrap entry a7")
    c.chk("#1  0x0000003ffffff09c in ?? ()" in b, "usertrap return address is userret")
    for i, exp in ((21, "0xc4c"), (22, "0x0"), (23, "0x4f1f"), (24, "0x1"), (25, "0x5"), (26, "0x4f10"), (27, "0x505050505050505")):
        c.chk(f"${i} = {exp}" in b, f"usertrap gdb value ${i} = {exp}")

    c.group("check8 prepare_return second pass")
    b = section(run_log, 8)
    c.eq(reg(b, "pc"), "0x8000245e", "second prepare_return pc")
    c.eq(reg(b, "sp"), "0x3fffffbfe0", "second prepare_return sp")
    c.eq(reg(b, "satp"), "0x8000000000087fff", "second prepare_return satp kernel")
    c.eq(reg(b, "stvec"), "0x80005570", "stvec is back to kernelvec")
    c.eq(reg(b, "sstatus"), "0x200000022", "second prepare_return sstatus")
    c.eq(reg(b, "sepc"), "0xc48", "second prepare_return sepc")
    c.chk("#1  0x000000008000264c in usertrap () at kernel/trap.c:88" in b, "called from usertrap line 88")
    c.chk("#2  0x0000003ffffff09c in ?? ()" in b, "stack link still userret")
    c.chk(reg(b, "stvec") != "0x3ffffff000" and reg(b, "stvec") == "0x80005570", "stvec toggled uservec -> kernelvec")

    c.group("cross-checks")
    c.eq(sym.get("usertrap"), 0x8000259A, "usertrap symbol matches VEC 44 pc")
    c.chk("$17 = 0x8000259a" in section(run_log, 3), "trapframe->kernel_trap matches usertrap")
    c.chk("$16 = 0x3fffffc000" in section(run_log, 3) and reg(section(run_log, 7), "sp") == "0x3fffffc000",
          "uservec loads sp from trapframe->kernel_sp")
    c.chk(reg(section(run_log, 5), "sscratch") == "0x0" and "VEC 35" in run_log and "sscratch=0" in run_log,
          "sscratch round trip consistent for a0=0 read")
    c.chk(reg(section(run_log, 2), "sepc") == "0x80001df0" and reg(section(run_log, 3), "sepc") == "0xc4c",
          "prepare_return rewrites sepc from trapframe->epc")
    headers = ["0", "1", "2", "3", "4", "4B", "5", "6", "7", "8"]
    c.chk(all(f"=== CHECK {h}:" in run_log for h in headers), "all ten CHECK headers present")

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
