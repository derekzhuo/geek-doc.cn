#!/usr/bin/env python3
"""XO-033 offline verification: check the saved GDB transcripts, disassembly and
source snapshot of xv6 swtch.S context switching against baseline fa2ddcb7ca87."""
import re
import sys
from pathlib import Path

COMMIT = "fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
SREGS = ["s0", "s1", "s2", "s3", "s4", "s5", "s6", "s7", "s8", "s9", "s10", "s11"]
REG14 = ["ra", "sp"] + SREGS
SWTCH = 0x800023B8
SAVED_PC = 0x800023EC
RET_PC = 0x80002420
FORKRET = 0x80001914
SCHEDULER = 0x80001D4E
SCHED_RET = SCHEDULER + 0x82
SCHED_FN = 0x80001E02
SCHED_FN_RET = SCHED_FN + 0x70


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


def hx(s):
    return int(s, 16)


def kv(rest):
    out = {}
    for k, v in re.findall(r"(\w+)=(\S+)", rest):
        out[k] = v
    return out


def parse_run1(log):
    sw = {}
    for line in log.splitlines():
        m = re.match(r"^SW(\d+) (ENTRY|SAVED|LOADED|LANDING) (.*)$", line)
        if not m:
            continue
        k = int(m.group(1))
        kind = m.group(2)
        d = kv(m.group(3))
        sw.setdefault(k, {})[kind] = d
    return sw


def parse_swtch_dis(dis):
    rows = []
    for line in dis.splitlines():
        m = re.match(r"^\s*([0-9a-f]+):\s+([0-9a-f]+)\s+(.*)$", line)
        if m:
            rows.append((int(m.group(1), 16), m.group(2), m.group(3).strip()))
    return rows


def parse_dis_by_func(path):
    text = path.read_text(encoding="utf-8", errors="replace")
    funcs = {}
    cur = None
    for line in text.splitlines():
        m = re.match(r"^===== (\w+) =====$", line)
        if m:
            cur = m.group(1)
            funcs[cur] = []
            continue
        m = re.match(r"^\s*([0-9a-f]+):\s+([0-9a-f]+)\s+(.*)$", line)
        if m and cur:
            funcs[cur].append((int(m.group(1), 16), m.group(2), m.group(3).strip()))
    return funcs


def parse_step(log):
    steps = {}
    for line in log.splitlines():
        m = re.match(r"^STEP (\d+) pc=0x([0-9a-f]+) (.*)$", line)
        if not m:
            continue
        k = int(m.group(1))
        d = kv(m.group(3))
        d["pc"] = m.group(2)
        steps[k] = d
    return steps


def regs_from(d):
    return [hx(d[r]) for r in REG14]


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    c = Checker()

    run1 = (out / "run1.log").read_text(encoding="utf-8", errors="replace")
    run2 = (out / "run2.log").read_text(encoding="utf-8", errors="replace")
    serial1 = (out / "serial-run1.log").read_text(encoding="utf-8", errors="replace")
    serial2 = (out / "serial-run2.log").read_text(encoding="utf-8", errors="replace")
    dis = (out / "swtch-disassembly.txt").read_text(encoding="utf-8", errors="replace")
    env = (out / "environment.log").read_text(encoding="utf-8", errors="replace")
    syms = (out / "kernel-symbols.txt").read_text(encoding="utf-8", errors="replace")
    snap = (out / "source-snapshot.txt").read_text(encoding="utf-8", errors="replace")
    restore = (out / "restore-check.txt").read_text(encoding="utf-8", errors="replace")
    commit = (out / "commit.txt").read_text(encoding="utf-8").strip()
    callers = parse_dis_by_func(out / "callers-disassembly.txt")

    c.group("baseline and environment")
    c.eq(commit, COMMIT, "baseline commit")
    c.chk(f"source_commit={COMMIT}" in env, "environment source commit")
    c.chk("XO033_ENV_BEGIN" in env and "XO033_ENV_END" in env, "environment block markers")
    c.chk("qemu=QEMU emulator version 8.2.2" in env, "container QEMU 8.2.2")
    c.chk("gdb-multiarch=GNU gdb" in env and "15.1" in env, "container gdb-multiarch 15.1")
    c.chk("gcc-riscv64-unknown-elf=" in env and "13.2.0" in env, "container riscv64 gcc 13.2.0")
    c.chk("git_commit=fa2ddcb7ca87a77af579380a6eafd5aff163b44f" in env, "container /opt/xv6 commit")
    c.chk("opt_xv6_git_diff_exit=0" in env and "opt_xv6_status_empty=1" in env, "/opt/xv6 clean before run")
    c.chk("gdb_rc=0" in run1, "run1 gdb exited cleanly")
    c.chk("gdb_rc=0" in run2, "run2 gdb exited cleanly")
    c.chk("=== CAPTURE DONE ===" in run1, "run1 capture completed")
    c.chk("=== STEP DONE ===" in run2, "run2 step trace completed")
    c.chk(
        not re.search(r"Cannot access memory|No symbol|Attempt to use a type|Error in tested|Python Exception", run1),
        "no gdb/Python inspection error in run1.log",
    )
    c.chk(
        not re.search(r"Cannot access memory|No symbol|Attempt to use a type|Error in tested|Python Exception", run2),
        "no gdb/Python inspection error in run2.log",
    )
    for sname, text in (("run1", serial1), ("run2", serial2)):
        c.chk("init: starting sh" in text, f"{sname} serial shows init and sh")
        c.chk("README" in text, f"{sname} serial shows ls listing")
        c.chk(len(re.findall(r"^\$ ", text, re.M)) >= 2, f"{sname} serial shows two shell prompts")
        c.chk(text.rstrip().endswith("$"), f"{sname} serial ends at shell prompt")
    rc = dict(line.split("=", 1) for line in restore.splitlines() if "=" in line)
    for k in ("opt_before_diff_exit", "opt_after_diff_exit", "src_before_diff_exit", "src_after_diff_exit"):
        c.eq(rc.get(k), "0", f"restore {k}")
    for k in ("opt_before_status_empty", "opt_after_status_empty", "src_before_status_empty", "src_after_status_empty"):
        c.eq(rc.get(k), "1", f"restore {k}")
    c.eq(rc.get("commit"), COMMIT, "restore commit")
    c.chk((out / "upstream-before.diff").stat().st_size == 0, "upstream-before.diff empty")
    c.chk((out / "upstream-after.diff").stat().st_size == 0, "upstream-after.diff empty")

    c.group("symbols and callers disassembly")
    sym = {}
    for line in syms.splitlines():
        p = line.split()
        if len(p) == 3:
            sym[p[2]] = int(p[0], 16)
    c.eq(sym.get("swtch"), SWTCH, "swtch symbol")
    c.eq(sym.get("scheduler"), SCHEDULER, "scheduler symbol")
    c.eq(sym.get("sched"), SCHED_FN, "sched symbol")
    c.eq(sym.get("forkret"), FORKRET, "forkret symbol")
    c.eq(sym.get("stack0"), 0x80007890, "stack0 symbol")
    c.eq(sym.get("cpus"), 0x8000F9B8, "cpus symbol")
    c.eq(sym.get("proc"), 0x8000FDB8, "proc symbol")
    c.eq(sym.get("yield"), 0x80001EBC, "yield symbol")
    c.eq(sym.get("sleep"), 0x80001F24, "sleep symbol")
    c.eq(sym.get("prepare_return"), 0x8000245E, "prepare_return symbol")

    sch = callers.get("scheduler", [])
    scd = callers.get("sched", [])
    c.eq(len(sch), 62, "scheduler disassembled to 62 instructions")
    c.eq(len(scd), 65, "sched disassembled to 65 instructions")
    c.chk(any(r[0] == 0x80001E8A and r[2] == "ret" for r in scd), "sched() own ret sits at 0x80001e8a")
    sch_jal = [r for r in sch if "jal" in r[2] and "800023b8 <swtch>" in r[2]]
    scd_jal = [r for r in scd if "jal" in r[2] and "800023b8 <swtch>" in r[2]]
    c.eq(len(sch_jal), 1, "scheduler has exactly one call to swtch")
    c.eq(len(scd_jal), 1, "sched has exactly one call to swtch")
    c.eq(sch_jal[0][0], SCHED_RET - 4, "scheduler swtch call-site address")
    c.eq(scd_jal[0][0], SCHED_FN_RET - 4, "sched swtch call-site address")
    sch_addrs = [r[0] for r in sch]
    scd_addrs = [r[0] for r in scd]
    c.chk(SCHED_RET in sch_addrs, "scheduler return address 0x80001dd0 is next instruction")
    c.chk(SCHED_FN_RET in scd_addrs, "sched return address 0x80001e72 is next instruction")
    c.chk(any("addi\ta1,s1,96" in r[2] for r in sch), "scheduler passes &p->context = p + 96 as a1")
    c.chk(any("addi\ta0,s1,96" in r[2] for r in scd), "sched passes &p->context = p + 96 as a0")
    c.chk(any("cpus+0x8" in r[2] for r in sch), "scheduler uses cpus[k].context = cpus + 8")
    c.chk(any("cpus+0x8" in r[2] for r in scd), "sched uses cpus[k].context = cpus + 8")
    c.chk(any("addi\ts1,s1,360" in r[2] for r in sch), "sizeof(struct proc) = 360 from scheduler loop")
    c.chk(any("li\ts2,3" in r[2] for r in sch), "scheduler compares p->state with RUNNABLE (3)")
    c.chk(any("li\ts8,4" in r[2] for r in sch), "scheduler writes RUNNING (4)")
    c.eq(len(callers.get("yield", [])), 18, "yield disassembled to 18 instructions")
    c.eq(len(callers.get("sleep", [])), 20, "sleep disassembled to 20 instructions")
    c.eq(len(callers.get("forkret", [])), 51, "forkret disassembled to 51 instructions")

    c.group("swtch disassembly and source")
    rows = parse_swtch_dis(dis)
    c.eq(len(rows), 29, "swtch instruction count")
    c.eq(rows[0][0], SWTCH, "swtch first instruction address")
    c.eq(rows[-1][0], RET_PC, "swtch last instruction address")
    c.chk(rows[-1][2] == "ret", "last instruction is ret")
    expected = [("sd", "ra", 0), ("sd", "sp", 8)] + [("sd", r, 16 + 8 * i) for i, r in enumerate(SREGS)] \
               + [("ld", "ra", 0), ("ld", "sp", 8)] + [("ld", r, 16 + 8 * i) for i, r in enumerate(SREGS)]
    parsed = []
    for addr, enc, text in rows[:-1]:
        m = re.match(r"^(sd|ld)\s+(\w+),(-?\d+)\((a0|a1)\)$", text)
        parsed.append((m.group(1), m.group(2), int(m.group(3)), m.group(4)) if m else ("bad", "", 0, ""))
    c.eq(len(parsed), 28, "28 memory instructions before ret")
    c.eq([(p[0], p[1], p[2]) for p in parsed], expected, "14 sd a0 + 14 ld a1 register/offset order")
    c.chk(all(p[3] == "a0" for p in parsed[:14]), "all saves use old context a0")
    c.chk(all(p[3] == "a1" for p in parsed[14:]), "all loads use new context a1")
    c.eq([rows[i][0] for i in (14, 28)], [SAVED_PC, RET_PC], "first ld and ret addresses")
    c.eq(SAVED_PC - SWTCH, 0x34, "14 save instructions occupy 0x34 bytes")
    c.eq(RET_PC - SWTCH, 0x68, "14 save + 14 load instructions occupy 0x68 bytes")
    c.eq(sum(1 for _, enc, _ in rows if len(enc) == 4), 5, "five 2-byte compressed instructions (s0/s1 saves+loads, ret)")
    c.eq(sum(len(bytes.fromhex(enc)) for _, enc, _ in rows), 0x6A, "swtch total size 0x6a (106) bytes")

    snap_lines = {}
    for line in snap.splitlines():
        m = re.match(r"^\s*(\d+)\s+(.*)$", line)
        if m and int(m.group(1)) not in snap_lines:
            snap_lines[int(m.group(1))] = m.group(2)
    # first numbered block is kernel/swtch.S: lines 10..23 sd, 25..38 ld, 40 ret
    sw_nums = [10, 11] + list(range(12, 24)) + [25, 26] + list(range(27, 39)) + [40]
    sw_text = "\n".join(snap_lines.get(n, "") for n in sw_nums)
    c.chk("sd ra, 0(a0)" in sw_text and "sd sp, 8(a0)" in sw_text, "swtch.S lines 10-11")
    c.chk(all(f"sd s{i}, {16 + 8 * i}(a0)" in sw_text for i in range(12)), "swtch.S saves s0-s11 lines 12-23")
    c.chk("ld ra, 0(a1)" in sw_text and "ld sp, 8(a1)" in sw_text, "swtch.S loads ra/sp lines 25-26")
    c.chk(all(f"ld s{i}, {16 + 8 * i}(a1)" in sw_text for i in range(12)), "swtch.S loads s0-s11 lines 27-38")
    c.chk("ret" in sw_text, "swtch.S line 40 ret")
    # line numbers inside proc.c/proc.h may collide after later blocks; search whole snapshot instead
    c.chk("struct context {" in snap and "// callee-saved" in snap and "uint64 s11;" in snap, "proc.h struct context layout")
    c.chk("struct context context; // swtch() here to enter scheduler()." in snap, "cpu has its own context")
    c.chk("struct context context;      // swtch() here to run process" in snap, "proc has its own context")
    c.chk("143\t  // Set up new context to start executing at forkret," in snap, "allocproc comment at line 143")
    c.chk("145\t  memset(&p->context, 0, sizeof(p->context));" in snap, "allocproc clears context at line 145")
    c.chk("146\t  p->context.ra = (uint64)forkret;" in snap, "allocproc sets context.ra=forkret at line 146")
    c.chk("147\t  p->context.sp = p->kstack + PGSIZE;" in snap, "allocproc sets context.sp=kstack+PGSIZE at line 147")
    c.chk("358\t  p->state = ZOMBIE;" in snap, "kexit sets ZOMBIE at line 358")
    c.chk("362\t  // Jump into the scheduler, never to return." in snap, "kexit comment never to return")
    c.chk("363\t  sched();" in snap and "364\t  panic(\"zombie exit\");" in snap, "kexit calls sched then panics if it ever returned")
    c.chk("451\t        p->state = RUNNING;" in snap, "scheduler sets RUNNING at line 451")
    c.chk("453\t        swtch(&c->context, &p->context);" in snap, "scheduler calls swtch(cpu, proc) at line 453")
    c.chk("495\t  swtch(&p->context, &mycpu()->context);" in snap, "sched calls swtch(proc, cpu) at line 495")
    c.chk("505\t  p->state = RUNNABLE;" in snap and "506\t  sched();" in snap, "yield sets RUNNABLE then sched at lines 505-506")
    c.chk("568\t    p->state = SLEEPING;" in snap and "569\t    sched();" in snap, "sleep sets SLEEPING then sched at lines 568-569")
    c.chk("513\tforkret(void)" in snap and "520\t  release(&p->lock);" in snap, "forkret entry and lock release")

    c.group("run1 switch structure")
    sw = parse_run1(run1)
    ks = sorted(sw)
    n = len(ks)
    c.eq(n, 24, "24 switches captured")
    c.eq(ks, list(range(1, 25)), "switch indices are exactly SW01..SW24")
    c.eq(len(re.findall(r"^SW\d+ ENTRY ", run1, re.M)), n, "one ENTRY per switch")
    c.eq(len(re.findall(r"^SW\d+ SAVED ", run1, re.M)), n, "one SAVED per switch")
    c.eq(len(re.findall(r"^SW\d+ LOADED ", run1, re.M)), n, "one LOADED per switch")
    c.eq(len(re.findall(r"^SW\d+ LANDING ", run1, re.M)), n, "one LANDING per switch")
    c.chk(all(all(kind in sw[k] for kind in ("ENTRY", "SAVED", "LOADED", "LANDING")) for k in ks), "all four checkpoints present for every switch")
    c.chk(all(hx(sw[k]["ENTRY"]["pc"]) == SWTCH for k in ks), "every ENTRY pc is swtch entry")
    c.chk(all(hx(sw[k]["SAVED"]["pc"]) == SAVED_PC for k in ks), "every SAVED pc is first ld")
    c.chk(all(hx(sw[k]["LOADED"]["pc"]) == RET_PC for k in ks), "every LOADED pc is ret")

    cpu_ctx = sym["cpus"] + 8
    proc_base = sym["proc"]
    ctx_off = 96
    proc_size = 360
    def ctx_of(idx):
        return proc_base + ctx_off + idx * proc_size
    c.eq(ctx_of(1), 0x8000FF80, "proc[1].context address")
    c.eq(ctx_of(2), 0x800100E8, "proc[2].context address")

    c.group("run1 entry classification and stack ranges")
    all_ctx_valid = True
    one_side_cpu = True
    old_ctxs = {}
    new_ctxs = {}
    for k in ks:
        e = sw[k]["ENTRY"]
        a0 = hx(e["a0"])
        a1 = hx(e["a1"])
        old_ctxs[k] = a0
        new_ctxs[k] = a1
        valid = []
        for a in (a0, a1):
            valid.append(a == cpu_ctx or (a - ctx_off - proc_base) >= 0 and (a - ctx_off - proc_base) % proc_size == 0 and (a - ctx_off - proc_base) // proc_size < 64)
        all_ctx_valid = all_ctx_valid and all(valid)
        one_side_cpu = one_side_cpu and ((a0 == cpu_ctx) != (a1 == cpu_ctx))
        c.chk(a0 != a1, f"SW{k:02d} old and new context differ")
        c.chk(e["old_kind"].startswith("proc") or e["old_kind"] == "CPU", f"SW{k:02d} old_kind recognized")
        c.chk(e["new_kind"].startswith("proc") or e["new_kind"] == "CPU", f"SW{k:02d} new_kind recognized")
    c.chk(all_ctx_valid, "all a0/a1 point to cpu or proc context slots")
    c.chk(one_side_cpu, "every switch is CPU<->proc, no direct proc->proc swtch")
    c.eq(len([k for k in ks if sw[k]["ENTRY"]["old_kind"] == "CPU"]), len([k for k in ks if sw[k]["ENTRY"]["new_kind"].startswith("proc")]), "CPU->proc count matches proc->CPU count")
    c.chk(all(hx(sw[k]["ENTRY"]["old_state"]) != 4 for k in ks if sw[k]["ENTRY"]["old_kind"].startswith("proc")), "no proc switches out while RUNNING (sched invariant)")
    c.chk(all(sw[k]["ENTRY"]["new_state"] == "4" for k in ks if sw[k]["ENTRY"]["new_kind"].startswith("proc")), "every proc chosen by scheduler is RUNNING at swtch")
    c.chk(all(hx(sw[k]["ENTRY"]["a0"]) == cpu_ctx for k in ks if sw[k]["ENTRY"]["old_kind"] == "CPU"), "old CPU context is cpus[0].context")
    c.chk(all(hx(sw[k]["ENTRY"]["a1"]) == cpu_ctx for k in ks if sw[k]["ENTRY"]["new_kind"] == "CPU"), "new CPU context is cpus[0].context")

    c.group("run1 save/restore proof")
    save_ok = True
    load_ok = True
    land_ok = True
    saved_vals = {}
    for k in ks:
        e = sw[k]["ENTRY"]
        s = sw[k]["SAVED"]
        l = sw[k]["LOADED"]
        land = sw[k]["LANDING"]
        entry_regs = [hx(e[r]) for r in REG14]
        oldmem = [hx(x) for x in s["oldmem"].split(",")]
        newmem = [hx(x) for x in s["newmem"].split(",")]
        loaded = [hx(l[r]) for r in REG14]
        saved_vals[k] = (entry_regs, oldmem, newmem, loaded)
        c.eq(len(oldmem), 14, f"SW{k:02d} old context has 14 words")
        c.eq(len(newmem), 14, f"SW{k:02d} new context has 14 words")
        c.chk(oldmem == entry_regs, f"SW{k:02d} old->ra/sp/s0..s11 equals registers before switch")
        c.chk(loaded == newmem, f"SW{k:02d} registers after 14 ld equal new context memory")
        c.eq(hx(land["pc"]), loaded[0], f"SW{k:02d} ret lands at new->ra")
        c.eq(hx(land["sp"]), loaded[1], f"SW{k:02d} sp after ret equals new->sp")
        c.eq(hx(land["ra"]), loaded[0], f"SW{k:02d} ra on landing equals new->ra")
        c.eq(hx(land["a0"]), hx(e["a0"]), f"SW{k:02d} a0 survives swtch")
        c.eq(hx(land["a1"]), hx(e["a1"]), f"SW{k:02d} a1 survives swtch")
        save_ok = save_ok and oldmem == entry_regs
        load_ok = load_ok and loaded == newmem
        land_ok = land_ok and hx(land["pc"]) == loaded[0] and hx(land["sp"]) == loaded[1]
    c.chk(save_ok, "all switches prove save into old context")
    c.chk(load_ok, "all switches prove restore from new context")
    c.chk(land_ok, "all switches prove ret target/sp from new context")

    c.group("run1 stack separation")
    stack0 = sym["stack0"]
    stack0_end = stack0 + 0x1000
    for k in ks:
        e = sw[k]["ENTRY"]
        l = sw[k]["LOADED"]
        _, oldmem, newmem, loaded = saved_vals[k]
        if e["old_kind"] == "CPU":
            c.chk(stack0 <= hx(e["sp"]) < stack0_end, f"SW{k:02d} CPU old sp in stack0 range")
            c.chk(stack0 <= oldmem[1] < stack0_end, f"SW{k:02d} CPU saved sp in stack0 range")
        else:
            ks_ = hx(e["old_kstack"])
            c.chk(ks_ <= hx(e["sp"]) < ks_ + 0x1000, f"SW{k:02d} proc old sp in its kstack")
            c.chk(ks_ <= oldmem[1] < ks_ + 0x1000, f"SW{k:02d} proc saved sp in its kstack")
        if e["new_kind"].startswith("proc"):
            ks_ = hx(e["new_kstack"])
            c.chk(ks_ <= loaded[1] <= ks_ + 0x1000, f"SW{k:02d} new proc sp in its kstack")
            c.chk(ks_ <= newmem[1] <= ks_ + 0x1000, f"SW{k:02d} new proc saved sp in its kstack")
    proc_sp_all = [hx(sw[k]["ENTRY"]["sp"]) for k in ks if sw[k]["ENTRY"]["old_kind"].startswith("proc")]
    cpu_sp_all = [hx(sw[k]["ENTRY"]["sp"]) for k in ks if sw[k]["ENTRY"]["old_kind"] == "CPU"]
    c.chk(all(sp >= 0x3FFF000000 for sp in proc_sp_all), "all proc sp values live in high kernel-stack region")
    c.chk(all(stack0 <= sp < stack0_end for sp in cpu_sp_all), "all CPU sp values live in stack0 region")
    c.chk(set(hx(sw[k]["LOADED"]["sp"]) for k in ks if sw[k]["ENTRY"]["new_kind"] == "CPU") == {0x80008810}, "return to scheduler always loads sp=0x80008810")

    c.group("run1 switch categories")
    cpu_to_proc = [k for k in ks if sw[k]["ENTRY"]["old_kind"] == "CPU" and sw[k]["ENTRY"]["new_kind"].startswith("proc")]
    proc_to_cpu = [k for k in ks if sw[k]["ENTRY"]["old_kind"].startswith("proc") and sw[k]["ENTRY"]["new_kind"] == "CPU"]
    c.eq(cpu_to_proc, [1, 3, 5, 7, 9, 11, 13, 15, 17, 19, 21, 23], "12 CPU->proc switches are the odd SW01..SW23")
    c.eq(proc_to_cpu, [2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22, 24], "12 proc->CPU switches are the even SW02..SW24")
    c.eq(len(cpu_to_proc) + len(proc_to_cpu), n, "all 24 switches classified into the two directions")
    sleep_sw = [k for k in proc_to_cpu if sw[k]["ENTRY"]["old_state"] == "2"]
    yield_sw = [k for k in proc_to_cpu if sw[k]["ENTRY"]["old_state"] == "3"]
    zombie_sw = [k for k in proc_to_cpu if sw[k]["ENTRY"]["old_state"] == "5"]
    c.eq(sleep_sw, [2, 6], "sleep -> scheduler switches are SW02 and SW06")
    c.eq(yield_sw, [4, 8, 10, 12, 14, 16, 18, 20, 24], "yield -> scheduler switches are 9 even SW04..SW24")
    c.eq(zombie_sw, [22], "exit (ZOMBIE) -> scheduler switch is SW22")
    c.chk(all(sw[k]["ENTRY"]["old_name"] in ("sh", "ls") for k in proc_to_cpu), "proc->CPU switches come from sh/ls")
    c.chk(all(sw[k]["LANDING"]["pc"] == f"0x{SCHED_RET:x}" for k in proc_to_cpu), "all proc->CPU switches land in scheduler")
    c.eq([k for k in cpu_to_proc if hx(sw[k]["LANDING"]["pc"]) == FORKRET], [3], "only SW03 lands at forkret among CPU->proc")
    for k in ks:
        e = sw[k]["ENTRY"]
        land_pc = hx(sw[k]["LANDING"]["pc"])
        if e["old_kind"] == "CPU":
            c.chk(land_pc in (SCHED_FN_RET, FORKRET), f"SW{k:02d} CPU->proc lands in sched return or forkret")
            c.chk(sw[k]["LANDING"]["sp"] == sw[k]["LOADED"]["sp"], f"SW{k:02d} landing sp matches loaded sp")

    # forkret first-run child
    first_children = []
    for k in cpu_to_proc:
        e = sw[k]["ENTRY"]
        _, _, newmem, loaded = saved_vals[k]
        if e["new_name"] == "sh" and loaded[0] == FORKRET:
            first_children.append(k)
    c.eq(len(first_children), 1, "exactly one fork child first scheduling via context.ra=forkret")
    c.eq(first_children, [3], "fork child first scheduling is SW03")
    if first_children:
        k = first_children[0]
        e = sw[k]["ENTRY"]
        _, _, newmem, loaded = saved_vals[k]
        c.eq(loaded[0], FORKRET, "child context.ra is forkret")
        c.eq(loaded[1], hx(e["new_kstack"]) + 0x1000, "child context.sp is kstack+PGSIZE")
        c.eq(newmem[2:], [0] * 12, "child context s0-s11 zeroed by allocproc memset")
        c.eq(hx(sw[k]["LANDING"]["pc"]), FORKRET, "first child lands at forkret")
        c.eq(hx(sw[k]["LANDING"]["sp"]), hx(e["new_kstack"]) + 0x1000, "first child lands on top of its kstack")

    # exit never returns
    if zombie_sw:
        zk = zombie_sw[0]
        zctx = hx(sw[zk]["ENTRY"]["a0"])
        c.eq(sw[zk]["ENTRY"]["old_name"], "ls", "zombie switch comes from ls")
        c.eq(hx(sw[zk]["LANDING"]["pc"]), SCHED_RET, "exit switch lands back in scheduler, not in exiting proc")
        c.chk(all(old_ctxs[k] != zctx and new_ctxs[k] != zctx for k in ks if k > zk), "exited proc context is never loaded again in log")
        later_parent = [k for k in ks if k > zk and sw[k]["ENTRY"]["old_kind"] == "CPU" and sw[k]["ENTRY"]["new_kind"] == "proc1"]
        c.eq(later_parent, [23], "scheduler switches back to parent sh (SW23) after child exit")
        c.eq(sw[zk]["SAVED"]["oldmem"].split(",")[0], f"0x{SCHED_FN_RET:x}", "exit saved context.ra is sched return address")

    c.group("run2 29-instruction single step")
    steps = parse_step(run2)
    c.eq(sorted(steps), list(range(30)), "STEP 00..29 present")
    c.eq(len(rows), 29, "29 disassembly rows cover the 30 step states")
    pc_ok = True
    for i in range(0, 29):
        pc_ok = pc_ok and hx(steps[i]["pc"]) == rows[i][0]
    c.chk(pc_ok, "STEP 00..28 pc follow swtch disassembly order instruction by instruction")
    c.eq(hx(steps[14]["pc"]), SAVED_PC, "STEP 14 reaches first ld address")
    c.eq(hx(steps[28]["pc"]), RET_PC, "STEP 28 reaches ret")
    entry_regs2 = [hx(steps[0][r]) for r in REG14]
    newmem2 = [hx(x) for x in steps[0]["newmem"].split(",")]
    c.eq(len(newmem2), 14, "STEP 00 newmem has 14 words")
    c.eq(hx(steps[0]["a0"]), cpu_ctx, "run2 first switch old context is CPU")
    c.eq(hx(steps[0]["a1"]), ctx_of(1), "run2 first switch new context is proc[1]")
    c.chk(all([hx(steps[i][r]) for r in REG14] == entry_regs2 for i in range(0, 15)), "registers unchanged through 14 sd (STEP 00..14)")
    oldmem2 = [hx(x) for x in steps[14]["oldmem"].split(",")]
    c.chk(oldmem2 == entry_regs2, "STEP 14 old context memory equals entry registers")
    c.eq(hx(steps[15]["ra"]), newmem2[0], "STEP 15 ld ra loaded new->ra")
    c.eq(hx(steps[16]["sp"]), newmem2[1], "STEP 16 ld sp loaded new->sp")
    c.eq(hx(steps[17]["s0"]), newmem2[2], "STEP 17 ld s0 loaded new->s0")
    c.chk([hx(steps[28][r]) for r in REG14] == newmem2, "STEP 28 registers equal new context memory")
    c.eq(hx(steps[29]["pc"]), newmem2[0], "STEP 29 ret lands at new->ra")
    c.eq(hx(steps[29]["sp"]), newmem2[1], "STEP 29 sp equals new->sp")
    c.eq(hx(steps[29]["ra"]), newmem2[0], "STEP 29 ra equals new->ra")
    c.eq(hx(steps[29]["pc"]), SCHED_FN_RET, "run2 landing is sched() swtch return address 0x80001e72")
    c.eq(hx(steps[0]["pc"]), SWTCH, "STEP 00 starts at swtch")
    c.chk(steps[15]["ra"] != steps[14]["ra"], "ra changes on STEP 15 (loaded from new context)")

    c.group("cross-checks")
    c.eq(hx(sw[1]["ENTRY"]["a0"]), hx(steps[0]["a0"]), "run1 SW01 old ctx equals run2 first old ctx")
    c.eq(hx(sw[1]["ENTRY"]["a1"]), hx(steps[0]["a1"]), "run1 SW01 new ctx equals run2 first new ctx")
    c.eq(hx(sw[1]["ENTRY"]["pc"]), hx(steps[0]["pc"]), "run1 SW01 pc equals run2 STEP 00 pc")
    c.chk([hx(x) for x in sw[1]["SAVED"]["newmem"].split(",")][:2] == newmem2[:2], "run1 SW01 new context ra/sp equals run2 new context ra/sp")
    c.eq(hx(steps[29]["pc"]), hx(sw[1]["LOADED"]["ra"]), "run2 landing address equals run1 SW01 loaded ra")
    c.chk("old_state=5" in run1 and f"0x{ctx_of(2):x}" in run1, "zombie exit belongs to proc[2] context")
    c.chk("proc2 new_pid=3" in run1, "proc[2] pid is 3")
    c.chk("proc1 new_pid=2" in run1, "proc[1] pid is 2")
    c.eq(hx(sw[1]["ENTRY"]["new_kstack"]), 0x3FFFFFB000, "sh kstack base 0x3fffffb000")
    c.eq(hx(sw[3]["ENTRY"]["new_kstack"]), 0x3FFFFF9000, "fork child kstack base 0x3fffff9000")

    total = c.checks
    bad = total - len(c.errors)
    for name, (cnt, ok) in c.groups.items():
        print(f"{'PASS' if ok == cnt else 'FAIL'} {name}: {ok}/{cnt}")
    for e in c.errors:
        print("ERROR", e)
    print(f"checks={total} passed={bad} errors={len(c.errors)}")
    return 1 if c.errors else 0


if __name__ == "__main__":
    sys.exit(main())
