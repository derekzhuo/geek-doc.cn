#!/usr/bin/env python3
"""Offline verification for the xo-015 trampoline/trapframe mapping log."""

import hashlib
import re
import sys
from pathlib import Path

EXPECTED_COMMIT = "fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
EXPECTED_IMAGE_ID = "sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c"

PGSIZE = 4096
MAXVA = 1 << 38
TRAMPOLINE = MAXVA - PGSIZE
TRAPFRAME = TRAMPOLINE - PGSIZE
KERNBASE = 0x80000000
PHYSTOP = 0x88000000
NPROC = 64
USERSTACK = 1

PTE_V, PTE_R, PTE_W, PTE_X, PTE_U = 1, 2, 4, 8, 16
EXPECT_TRAMP = PTE_V | PTE_R | PTE_X
EXPECT_TRAPF = PTE_V | PTE_R | PTE_W
EXPECT_TEXT = PTE_V | PTE_R | PTE_X | PTE_U
EXPECT_DATA = PTE_V | PTE_R | PTE_W | PTE_U

META_RE = re.compile(
    r"^XO015_META role=(\w+) pid=(\d+) sz=0x([0-9A-Fa-f]+) "
    r"trapframe=0x([0-9A-Fa-f]+) kstack=0x([0-9A-Fa-f]+) "
    r"user_pt=0x([0-9A-Fa-f]+) kernel_pt=0x([0-9A-Fa-f]+) "
    r"trampoline=0x([0-9A-Fa-f]+)$"
)
PTE_RE = re.compile(
    r"^XO015_PTE role=(\w+) pid=(\d+) who=(user|kernel) va=0x([0-9A-Fa-f]+) "
    r"pte=0x([0-9A-Fa-f]+) pa=0x([0-9A-Fa-f]+) flags=0x([0-9A-Fa-f]+) "
    r"V=(\d) R=(\d) W=(\d) X=(\d) U=(\d)$"
)
TOUCH_RE = re.compile(r"^XO015_TOUCH role=(\w+) pid=(\d+) va=0x([0-9A-Fa-f]+)$")
WAIT_RE = re.compile(
    r"^XO015_WAIT role=parent child=(\w+) pid=(\d+) status=(-?\d+)$"
)
VALID_RE = re.compile(
    r"^XO015_VALID pid=(\d+) read=0x([0-9A-Fa-f]+) write=0x([0-9A-Fa-f]+)$"
)
DONE_RE = re.compile(r"^XO015_DONE pid=(\d+)$")
SURVIVED_RE = re.compile(r"^XO015_SURVIVED role=\w+ pid=\d+ read=0x[0-9A-Fa-f]+$")
FAULT1_RE = re.compile(r"^usertrap\(\): unexpected scause 0x([0-9a-f]+) pid=(\d+)$")
FAULT2_RE = re.compile(r"^\s+sepc=0x([0-9a-f]+) stval=0x([0-9a-f]+)$")
SYM_RE = re.compile(r"^([0-9A-Fa-f]+) T (trampoline|uservec|userret)$")

checks = []


def check(name, cond, detail=""):
    checks.append((name, bool(cond), detail))


def in_ram(pa):
    return KERNBASE <= pa < PHYSTOP and pa % PGSIZE == 0


def kstack_va(p):
    return TRAMPOLINE - ((p + 1) * 2 * PGSIZE)


def pte_pa(pte):
    if pte == 0 or pte == (1 << 64) - 1:
        return 0
    return ((pte >> 10) & 0xFFFFFFFFFFF) << 12


def report():
    failed = [(n, d) for n, ok, d in checks if not ok]
    for n, d in failed:
        print(f"FAIL: {n} ({d})")
    total = len(checks)
    if failed:
        print(f"FAILED: {len(failed)}/{total} checks")
    else:
        print(f"ALL {total} CHECKS PASSED")
    return 1 if failed else 0


def main():
    results = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("results")
    run1_path = results / "run1.log"
    check("results/run1.log exists", run1_path.is_file(), str(run1_path))
    if not run1_path.is_file():
        return report()

    text = run1_path.read_text(encoding="utf-8", errors="replace").replace(
        "\r\n", "\n"
    )
    lines = text.splitlines()

    metas = {}
    ptes = {}
    pte_lines = 0
    duplicate_conflicts = []
    touches = {}
    waits = {}
    valids = []
    dones = []
    faults = []

    i = 0
    while i < len(lines):
        line = lines[i]
        m = META_RE.match(line)
        if m:
            role = m.group(1)
            meta = {
                "role": role,
                "pid": int(m.group(2)),
                "sz": int(m.group(3), 16),
                "trapframe": int(m.group(4), 16),
                "kstack": int(m.group(5), 16),
                "user_pt": int(m.group(6), 16),
                "kernel_pt": int(m.group(7), 16),
                "trampoline": int(m.group(8), 16),
            }
            check(f"meta role {role} unique", role not in metas, str(meta))
            metas[role] = meta
        m = PTE_RE.match(line)
        if m:
            pte_lines += 1
            role, pid, who = m.group(1), int(m.group(2)), m.group(3)
            va = int(m.group(4), 16)
            pte = int(m.group(5), 16)
            pa = int(m.group(6), 16)
            flags = int(m.group(7), 16)
            bits = [int(m.group(k)) for k in range(8, 13)]
            tag = f"{role}/{who}/0x{va:x}"
            exp_bits = [(pte >> b) & 1 for b in range(5)]
            check(
                f"{tag} printed flag bits match pte",
                bits == exp_bits and flags == (pte & 0x3FF),
                f"pte=0x{pte:x} flags=0x{flags:x} bits={bits}",
            )
            if pte == 0:
                exp_pa = 0
                check(f"{tag} zero pte has zero flag bits", bits == [0] * 5)
            else:
                check(f"{tag} not sentinel", pte != (1 << 64) - 1, f"0x{pte:x}")
                exp_pa = pte_pa(pte)
                check(
                    f"{tag} pa decoded from pte",
                    pa == exp_pa and pa % PGSIZE == 0,
                    f"pa=0x{pa:x} exp=0x{exp_pa:x}",
                )
                check(
                    f"{tag} physical page in RAM",
                    in_ram(pa),
                    f"0x{pa:x}",
                )
            key = (role, who, va)
            if key in ptes:
                if ptes[key] != pte:
                    duplicate_conflicts.append(key)
            else:
                ptes[key] = pte
        m = TOUCH_RE.match(line)
        if m:
            role = m.group(1)
            touch = {"role": role, "pid": int(m.group(2)),
                     "va": int(m.group(3), 16)}
            check(f"touch {role} unique", role not in touches, str(touch))
            touches[role] = touch
        m = WAIT_RE.match(line)
        if m:
            waits[m.group(1)] = (int(m.group(2)), int(m.group(3)))
        m = VALID_RE.match(line)
        if m:
            valids.append((int(m.group(1)), int(m.group(2), 16),
                           int(m.group(3), 16)))
        m = DONE_RE.match(line)
        if m:
            dones.append(int(m.group(1)))
        m = FAULT1_RE.match(line)
        if m:
            scause, pid = int(m.group(1), 16), int(m.group(2))
            nxt = lines[i + 1] if i + 1 < len(lines) else ""
            m2 = FAULT2_RE.match(nxt)
            check(f"fault pid {pid} has sepc/stval line", m2 is not None, nxt)
            if m2:
                faults.append(
                    {
                        "scause": scause,
                        "pid": pid,
                        "sepc": int(m2.group(1), 16),
                        "stval": int(m2.group(2), 16),
                    }
                )
                i += 1
        i += 1

    check("no duplicate pte conflicts", not duplicate_conflicts,
          str(duplicate_conflicts[:3]))

    # Every XO015 line is well formed.
    xo_lines = [l for l in lines if l.startswith("XO015")]
    allowed = 0
    for l in xo_lines:
        if (META_RE.match(l) or PTE_RE.match(l) or TOUCH_RE.match(l)
                or WAIT_RE.match(l) or VALID_RE.match(l)
                or DONE_RE.match(l) or SURVIVED_RE.match(l)):
            allowed += 1
    check("all XO015 lines well formed", allowed == len(xo_lines),
          f"{allowed}/{len(xo_lines)}")
    check("run1.log has 68 XO015 lines", len(xo_lines) == 68,
          f"count={len(xo_lines)}")
    check("run1.log has 54 XO015_PTE lines", pte_lines == 54,
          f"count={pte_lines}")
    check("no truncated XO015 fragments", text.count("XO015_") == len(xo_lines),
          f"raw={text.count('XO015_')} lines={len(xo_lines)}")

    # Protocol / roles.
    check("metas parent/child1/child2",
          set(metas) == {"parent", "child1", "child2"}, str(sorted(metas)))
    check("touches 3 fault roles",
          set(touches) == {"f_trapframe", "f_trampoline", "f_guard"},
          str(sorted(touches)))
    check("waits 6 children",
          set(waits) == {"child1", "child2", "f_trapframe", "f_trampoline",
                         "f_guard", "c_valid"},
          str(sorted(waits)))
    check("exactly one XO015_VALID", len(valids) == 1, str(valids))
    check("exactly one XO015_DONE", len(dones) == 1, str(dones))

    # Symbols and snapshot artifacts.
    symbols = {}
    sym_path = results / "kernel-symbols.txt"
    check("kernel-symbols.txt exists", sym_path.is_file(), str(sym_path))
    if sym_path.is_file():
        for l in sym_path.read_text().splitlines():
            m = SYM_RE.match(l.strip())
            if m:
                symbols[m.group(2)] = int(m.group(1), 16)
    check("symbols trampoline/uservec/userret present",
          set(symbols) == {"trampoline", "uservec", "userret"}, str(symbols))
    if set(symbols) == {"trampoline", "uservec", "userret"}:
        tramp_sym = symbols["trampoline"]
        check("uservec at trampoline offset", symbols["uservec"] == tramp_sym,
              f"0x{tramp_sym:x}")
        check("userret inside trampoline page",
              tramp_sym < symbols["userret"] < tramp_sym + PGSIZE,
              f"0x{symbols['userret']:x}")
        check("trampoline symbol page aligned", tramp_sym % PGSIZE == 0,
              f"0x{tramp_sym:x}")
    else:
        tramp_sym = None

    snap_path = results / "source-snapshot.txt"
    snap_text = snap_path.read_text() if snap_path.is_file() else ""
    check("source-snapshot.txt exists", snap_path.is_file(), str(snap_path))
    check("snapshot commit matches",
          f"commit={EXPECTED_COMMIT}" in snap_text)
    m_sha = re.search(r"^patch_sha256=([0-9a-f]{64})$", snap_text, re.M)
    m_csha = re.search(r"^ptprobe_c_sha256=([0-9a-f]{64})$", snap_text, re.M)
    check("snapshot patch sha recorded", m_sha is not None)
    check("snapshot ptprobe.c sha recorded", m_csha is not None)
    pkg_dir = results.resolve().parent
    for fname, m_ in (("xv6-ptprobe.patch", m_sha), ("ptprobe.c", m_csha)):
        p = pkg_dir / fname
        if p.is_file() and m_:
            h = hashlib.sha256(p.read_bytes()).hexdigest()
            check(f"{fname} sha256 matches snapshot", h == m_.group(1),
                  f"{h} vs {m_.group(1)}")
        else:
            check(f"{fname} available for sha check", False, str(p))
    check("snapshot diffstat 6 files 47 insertions",
          "6 files changed, 47 insertions(+)" in snap_text)
    for needle in (
        "#define TRAMPOLINE (MAXVA - PGSIZE)",
        "#define KSTACK(p) (TRAMPOLINE - ((p) + 1) * 2 * PGSIZE)",
        "#define TRAPFRAME (TRAMPOLINE - PGSIZE)",
        "SYS_ptprobe 23",
        "uint64 ptprobe(int, uint64);",
        'entry("ptprobe");',
        "$U/_ptprobe",
        "sys_ptprobe(void)",
    ):
        check(f"snapshot contains {needle}", needle in snap_text)

    m_marker = re.search(r"^([0-9A-Fa-f]+) b marker_buf$", snap_text, re.M)
    check("snapshot marker_buf symbol", m_marker is not None)
    marker_page = (int(m_marker.group(1), 16) & ~(PGSIZE - 1)) if m_marker else 0

    commit_path = results / "commit.txt"
    check("commit.txt matches fixed commit",
          commit_path.is_file()
          and commit_path.read_text().strip() == EXPECTED_COMMIT)
    for fname in ("upstream-before.diff", "upstream-after.diff"):
        p = results / fname
        check(f"{fname} is 0 bytes", p.is_file() and p.stat().st_size == 0,
              f"size={p.stat().st_size if p.is_file() else 'missing'}")
    rc_path = results / "restore-check.txt"
    rc = {}
    if rc_path.is_file():
        for l in rc_path.read_text().splitlines():
            if "=" in l:
                k, v = l.split("=", 1)
                rc[k] = v
    expected_rc = {
        "commit": EXPECTED_COMMIT,
        "opt_before_diff_exit": "0",
        "opt_before_status_empty": "1",
        "opt_after_diff_exit": "0",
        "opt_after_status_empty": "1",
        "src_before_diff_exit": "0",
        "src_before_status_empty": "1",
        "src_after_diff_exit": "0",
        "src_after_status_empty": "1",
    }
    for k, v in expected_rc.items():
        check(f"restore-check {k}={v}", rc.get(k) == v, rc.get(k, "missing"))
    env_path = results / "environment.log"
    env_text = env_path.read_text() if env_path.is_file() else ""
    check("environment.log exists", env_path.is_file())
    for needle in ("XO015_ENV_BEGIN", "XO015_ENV_END",
                   f"source_commit={EXPECTED_COMMIT}",
                   f"image_id={EXPECTED_IMAGE_ID}",
                   "opt_xv6_git_diff_exit=0", "opt_xv6_status_empty=1"):
        check(f"environment contains {needle}", needle in env_text)

    ptprobe_log = results / "ptprobe.log"
    if ptprobe_log.is_file():
        pl = ptprobe_log.read_text().splitlines()
        check("ptprobe.log has 68 lines", len(pl) == 68, f"{len(pl)}")
        check("ptprobe.log equals XO015 lines in run1.log", pl == xo_lines)
    else:
        check("ptprobe.log exists", False)

    # Per-process meta sanity.
    for role in ("parent", "child1", "child2"):
        if role not in metas:
            continue
        m = metas[role]
        pid = m["pid"]
        check(f"{role} sz page aligned", m["sz"] % PGSIZE == 0,
              f"0x{m['sz']:x}")
        check(f"{role} trapframe in RAM aligned",
              in_ram(m["trapframe"]), f"0x{m['trapframe']:x}")
        check(f"{role} user_pt in RAM aligned",
              in_ram(m["user_pt"]), f"0x{m['user_pt']:x}")
        check(f"{role} kernel_pt in RAM aligned",
              in_ram(m["kernel_pt"]), f"0x{m['kernel_pt']:x}")
        slot = None
        for p in range(NPROC):
            if kstack_va(p) == m["kstack"]:
                slot = p
                break
        check(f"{role} kstack equals KSTACK(slot)", slot is not None,
              f"0x{m['kstack']:x}")
        if slot is not None:
            check(f"{role} kstack slot within NPROC", 0 <= slot < NPROC,
                  f"slot={slot}")
        check(f"{role} trampoline symbol in RAM aligned",
              in_ram(m["trampoline"]), f"0x{m['trampoline']:x}")
        if tramp_sym is not None:
            check(f"{role} meta trampoline equals symbol",
                  m["trampoline"] == tramp_sym,
                  f"0x{m['trampoline']:x} vs 0x{tramp_sym:x}")

        def pte(who, va):
            return ptes.get((role, who, va))

        p = pte("user", TRAMPOLINE)
        check(f"{role} user TRAMPOLINE pte present", p is not None)
        if p is not None:
            check(f"{role} user TRAMPOLINE flags V|R|X no W/U",
                  (p & 0x1F) == EXPECT_TRAMP, f"0x{p:x}")
            check(f"{role} user TRAMPOLINE pa == trampoline symbol",
                  pte_pa(p) == m["trampoline"] and pte_pa(p) == tramp_sym,
                  f"0x{pte_pa(p):x}")
        k = pte("kernel", TRAMPOLINE)
        check(f"{role} kernel TRAMPOLINE pte present", k is not None)
        if k is not None:
            check(f"{role} kernel TRAMPOLINE flags V|R|X no W/U",
                  (k & 0x1F) == EXPECT_TRAMP, f"0x{k:x}")
            check(f"{role} kernel TRAMPOLINE pa == user TRAMPOLINE pa",
                  pte_pa(k) == pte_pa(p or 0) == m["trampoline"],
                  f"0x{pte_pa(k):x}")

        tf = pte("user", TRAPFRAME)
        check(f"{role} user TRAPFRAME pte present", tf is not None)
        if tf is not None:
            check(f"{role} user TRAPFRAME flags V|R|W no X/U",
                  (tf & 0x1F) == EXPECT_TRAPF, f"0x{tf:x}")
            check(f"{role} user TRAPFRAME pa == meta trapframe",
                  pte_pa(tf) == m["trapframe"],
                  f"0x{pte_pa(tf):x} vs 0x{m['trapframe']:x}")
        ktf = pte("kernel", TRAPFRAME)
        check(f"{role} kernel TRAPFRAME VA unmapped", ktf == 0,
              f"pte={ktf}")
        kdm = pte("kernel", m["trapframe"])
        check(f"{role} kernel direct-map of trapframe pa valid",
              kdm is not None and (kdm & 0x1F) == EXPECT_TRAPF
              and pte_pa(kdm) == m["trapframe"],
              f"pte={kdm}")
        kid = pte("kernel", m["trampoline"])
        check(f"{role} kernel identity map of trampoline page",
              kid is not None and (kid & 0x1F) == EXPECT_TRAMP
              and pte_pa(kid) == m["trampoline"], f"pte={kid}")

        tx = pte("user", 0)
        check(f"{role} user text page flags V|R|X|U",
              tx is not None and (tx & 0x1F) == EXPECT_TEXT,
              f"pte={tx}")
        mk = ptes.get((role, "user", marker_page))
        check(f"{role} user bss/data page flags V|R|W|U",
              mk is not None and (mk & 0x1F) == EXPECT_DATA,
              f"marker_page=0x{marker_page:x} pte={mk}")
        guard = ptes.get((role, "user", m["sz"] - 2 * PGSIZE))
        check(f"{role} user stack guard V|R|W U=0",
              guard is not None and (guard & 0x1F) == EXPECT_TRAPF,
              f"pte={guard}")
        stack_top = ptes.get((role, "user", m["sz"] - PGSIZE))
        check(f"{role} user stack top V|R|W|U",
              stack_top is not None and (stack_top & 0x1F) == EXPECT_DATA,
              f"pte={stack_top}")

        u_bigguard = ptes.get((role, "user", TRAMPOLINE - 3 * PGSIZE))
        k_bigguard = ptes.get((role, "kernel", TRAMPOLINE - 3 * PGSIZE))
        check(f"{role} user guard hole 0x%x unmapped" % (TRAMPOLINE - 3 * PGSIZE),
              u_bigguard == 0, f"pte={u_bigguard}")
        check(f"{role} kernel guard hole 0x%x unmapped" % (TRAMPOLINE - 3 * PGSIZE),
              k_bigguard == 0, f"pte={k_bigguard}")

        k0 = ptes.get((role, "kernel", kstack_va(0)))
        k1 = ptes.get((role, "kernel", kstack_va(1)))
        check(f"{role} kernel KSTACK(0) valid R|W",
              k0 is not None and (k0 & 0x1F) == EXPECT_TRAPF, f"pte={k0}")
        check(f"{role} kernel KSTACK(1) valid R|W",
              k1 is not None and (k1 & 0x1F) == EXPECT_TRAPF, f"pte={k1}")
        kg = ptes.get((role, "kernel", TRAMPOLINE - 5 * PGSIZE))
        check(f"{role} kernel guard hole 0x%x unmapped" % (TRAMPOLINE - 5 * PGSIZE),
              kg == 0, f"pte={kg}")
        ks = ptes.get((role, "kernel", m["kstack"]))
        check(f"{role} own kernel stack mapped V|R|W",
              ks is not None and (ks & 0x1F) == EXPECT_TRAPF, f"pte={ks}")
        ks_lo = ptes.get((role, "kernel", m["kstack"] - PGSIZE))
        ks_hi = ptes.get((role, "kernel", m["kstack"] + PGSIZE))
        check(f"{role} kernel stack lower guard unmapped", ks_lo == 0,
              f"pte={ks_lo}")
        check(f"{role} kernel stack upper guard unmapped", ks_hi == 0,
              f"pte={ks_hi}")

    # Cross-process checks.
    if all(r in metas for r in ("parent", "child1", "child2")):
        pids = [metas[r]["pid"] for r in ("parent", "child1", "child2")]
        check("three manager pids distinct", len(set(pids)) == 3, str(pids))
        tfs = [metas[r]["trapframe"] for r in ("parent", "child1", "child2")]
        check("trapframe pages distinct per process", len(set(tfs)) == 3,
              [hex(x) for x in tfs])
        kpts = [metas[r]["kernel_pt"] for r in ("parent", "child1", "child2")]
        check("kernel page table root shared", len(set(kpts)) == 1,
              [hex(x) for x in kpts])
        upts = [metas[r]["user_pt"] for r in ("parent", "child1", "child2")]
        check("user page table roots distinct", len(set(upts)) == 3,
              [hex(x) for x in upts])
        traps = [metas[r]["trampoline"] for r in ("parent", "child1", "child2")]
        check("trampoline address identical across procs", len(set(traps)) == 1,
              [hex(x) for x in traps])
        tramp_pas = []
        for r in ("parent", "child1", "child2"):
            for who in ("user", "kernel"):
                e = ptes.get((r, who, TRAMPOLINE))
                tramp_pas.append(pte_pa(e or 0))
        check("all 6 trampoline PTEs point to same physical page",
              len(set(tramp_pas)) == 1 and tramp_pas[0] == metas["parent"]["trampoline"],
              [hex(x) for x in tramp_pas])

    # Kernel-stack slot reuse observed between sequential children is allowed.
    if "child1" in metas and "child2" in metas:
        check("child1/child2 user_pt distinct",
              metas["child1"]["user_pt"] != metas["child2"]["user_pt"])

    # Fault tests.
    check("exactly 3 kernel scause reports", len(faults) == 3,
          f"count={len(faults)}")
    check("all fault scause == 0xd", all(f["scause"] == 0xD for f in faults),
          [hex(f["scause"]) for f in faults])
    check("no other usertrap() lines", text.count("usertrap()") == 3,
          f"count={text.count('usertrap()')}")
    expected_touch_va = {
        "f_trapframe": TRAPFRAME,
        "f_trampoline": TRAMPOLINE,
        "f_guard": (metas["parent"]["sz"] - 2 * PGSIZE)
        if "parent" in metas else None,
    }
    for role, exp_va in expected_touch_va.items():
        t = touches.get(role)
        check(f"touch {role} present", t is not None)
        if t is not None:
            check(f"touch {role} va expected 0x{exp_va:x}", t["va"] == exp_va,
                  f"0x{t['va']:x}")
    touch_pids = {t["role"]: t["pid"] for t in touches.values()}
    check("touch pids distinct", len(set(touch_pids.values())) == 3,
          str(touch_pids))
    meta_pids = {m["pid"] for m in metas.values()}
    check("touch pids distinct from meta pids",
          not (set(touch_pids.values()) & meta_pids), str(touch_pids))
    for f in faults:
        match_role = [r for r, p in touch_pids.items() if p == f["pid"]]
        check(f"fault pid {f['pid']} matches one touch", len(match_role) == 1,
              str(match_role))
        if match_role:
            t = touches[match_role[0]]
            check(f"fault stval matches touch va ({match_role[0]})",
                  f["stval"] == t["va"], f"0x{f['stval']:x}")
        check(f"fault pid {f['pid']} sepc in user text", 0 < f["sepc"] < 0x80000000,
              f"0x{f['sepc']:x}")

    for role in ("f_trapframe", "f_trampoline", "f_guard"):
        w = waits.get(role)
        check(f"wait {role} recorded", w is not None)
        if w is not None and role in touch_pids:
            check(f"wait {role} pid matches touch",
                  w[0] == touch_pids[role], f"{w}")
            check(f"wait {role} killed status -1", w[1] == -1, f"{w}")

    for role in ("child1", "child2", "c_valid"):
        w = waits.get(role)
        check(f"wait {role} status 0", w is not None and w[1] == 0, f"{w}")
    if valids and "c_valid" in waits:
        vpid, vread, vwrite = valids[0]
        check("valid pid matches wait", waits["c_valid"][0] == vpid,
              f"{vpid}")
        check("valid read constant", vread == 0x1122334455667788,
              f"0x{vread:x}")
        check("valid write == read ^ 1", vwrite == (vread ^ 1),
              f"0x{vwrite:x}")
    if "parent" in metas and valids:
        check("valid pid distinct from parent", valids[0][0] != metas["parent"]["pid"])
    if "parent" in metas and dones:
        check("DONE pid == parent pid", dones[0] == metas["parent"]["pid"],
              f"{dones[0]}")
    check("no XO015_SURVIVED lines",
          not any(SURVIVED_RE.match(l) for l in lines))

    # Session and cleanliness.
    check("shell prompt and ptprobe command seen", "$ ptprobe" in text)
    check("ptprobe appears in ls output",
          re.search(r"^ptprobe\s+2\s+\d+\s+\d+$", text, re.M) is not None)
    check("session end command seen", "$ echo xo015-session-end" in text)
    check("session end output seen", "\nxo015-session-end\n" in text)
    check("no panic in log", "panic" not in text.lower())
    check("no kerneltrap in log", "kerneltrap" not in text)

    return report()


if __name__ == "__main__":
    sys.exit(main())
