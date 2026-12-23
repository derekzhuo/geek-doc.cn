#!/usr/bin/env python3
"""Offline verifier for the xo-030 trap overhead evidence pack.

Reads results/cost-probe-cp{1,2,4}.log, results/run-cp{1,2,4}.log and the
metadata files, then independently recomputes the relations claimed by the
article and exits non-zero when any check fails.
"""

import hashlib
import re
import sys
from pathlib import Path

EXPECTED_COMMIT = "fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
SMP_LIST = (1, 2, 4)
N_ECALL = 20000
UART_BYTES = 16

failures = []
checks = 0


def check(name, cond, detail=""):
    global checks
    checks += 1
    if not cond:
        failures.append(f"{name}: {detail}" if detail else name)
        print(f"FAIL {name}: {detail}")
    return bool(cond)


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def parse_meta(line, tag):
    rest = line[len(tag):].strip()
    out = {}
    for tok in rest.split():
        if "=" in tok:
            k, v = tok.split("=", 1)
            out[k] = v
    return out


def dec(d, k):
    return int(d[k], 10)


def hexv(d, k):
    return int(d[k], 16)


def avg(total, count):
    return total / count if count else 0.0


def group_ok(prefix, g, c, s, mn, mx):
    if c == 0:
        check(f"{prefix} zero group has zero sum/min/max",
              s == 0 and mn == 0 and mx == 0, f"sum={s} min={mn} max={mx}")
        return
    check(f"{prefix} sum > 0", s > 0)
    check(f"{prefix} min > 0 and max >= min", mn > 0 and mx >= mn, f"min={mn} max={mx}")
    a = avg(s, c)
    check(f"{prefix} average within [min, max]",
          mn - 1e-6 <= a <= mx + 1e-6, f"avg={a:.1f} min={mn} max={mx}")


def parse_probe_file(path):
    lines = path.read_text().splitlines()
    tags = {}
    for line in lines:
        if not line.startswith("XO030_"):
            continue
        tag = line.split()[0]
        tags.setdefault(tag, line)
    meta = parse_meta(tags["XO030_META"], "XO030_META")
    base = parse_meta(tags["XO030_BASE"], "XO030_BASE")
    ecall = parse_meta(tags["XO030_ECALL"], "XO030_ECALL")
    timer = parse_meta(tags["XO030_TIMER"], "XO030_TIMER")
    dev = parse_meta(tags["XO030_DEV"], "XO030_DEV")
    done = parse_meta(tags["XO030_DONE"], "XO030_DONE")
    return lines, tags, meta, base, ecall, timer, dev, done


def main():
    results = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    pkg = results.resolve().parent
    check("results directory exists", results.is_dir(), str(results))

    # -------- package artifacts --------
    commit_path = results / "commit.txt"
    check("commit.txt matches fixed commit",
          commit_path.is_file() and commit_path.read_text().strip() == EXPECTED_COMMIT)
    snap_path = results / "source-snapshot.txt"
    snap = snap_path.read_text() if snap_path.is_file() else ""
    check("source-snapshot.txt exists", snap_path.is_file())
    check("snapshot commit matches", f"commit={EXPECTED_COMMIT}" in snap)
    m_p = re.search(r"^patch_sha256=([0-9a-f]{64})$", snap, re.M)
    m_c = re.search(r"^costprobe_c_sha256=([0-9a-f]{64})$", snap, re.M)
    check("snapshot patch sha recorded", m_p is not None)
    check("snapshot costprobe sha recorded", m_c is not None)
    patch_path = pkg / "xv6-trapcost.patch"
    probe_path = pkg / "costprobe.c"
    check("patch sha256 matches snapshot",
          patch_path.is_file() and m_p is not None and sha256(patch_path) == m_p.group(1))
    check("costprobe.c sha256 matches snapshot",
          probe_path.is_file() and m_c is not None and sha256(probe_path) == m_c.group(1))
    check("snapshot diffstat 9 files 124 insertions 4 deletions",
          "9 files changed, 124 insertions(+), 4 deletions(-)" in snap)
    needles = [
        "#define SYS_trapcost 23",
        "[SYS_trapcost] = sys_trapcost,",
        "w_mcounteren(r_mcounteren() | 7);",
        "w_scounteren(7);",
        "r_rdcycle()",
        "trap_stats_snapshot(tmp);",
        "initlock(&trapstatlock, \"trapstat\");",
        "if (kind == 1 && p->trapframe->a7 != SYS_trapcost)",
        "trap_record(4, r_rdcycle() - t0);",
        "trap_record(8, r_rdcycle() - t0);",
        "trap_record(12, r_rdcycle() - t0);",
        "trap_record(16, r_rdcycle() - t0);",
        "trap_record(20, r_rdcycle() - c0);",
        "trap_record(24, r_rdcycle() - c0);",
        "trap_record(28, r_rdcycle() - c0);",
        "copyout(p->pagetable, p->sz, addr, (char *)tmp, sizeof(tmp));",
        "uint64 trapcost(int, uint64);",
        "entry(\"trapcost\");",
        "$U/_costprobe",
    ]
    for needle in needles:
        check(f"snapshot contains {needle}", needle in snap)

    env_path = results / "environment.log"
    env = env_path.read_text() if env_path.is_file() else ""
    check("environment.log exists", env_path.is_file())
    for needle in (
        "XO030_ENV_BEGIN", "XO030_ENV_END", "image=geek-eda:xv6",
        "image_id=sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c",
        f"source_commit={EXPECTED_COMMIT}", "Python 3.12.3", "8.2.2", "13.2.0",
        "opt_xv6_git_diff_exit=0", "opt_xv6_status_empty=1",
        "smp=1,2,4",
    ):
        check(f"environment contains {needle}", needle in env)

    rc_path = results / "restore-check.txt"
    rc = rc_path.read_text() if rc_path.is_file() else ""
    rc_kv = dict(l.split("=", 1) for l in rc.splitlines() if "=" in l)
    check("restore-check commit", rc_kv.get("commit") == EXPECTED_COMMIT)
    for key in ("opt_before_diff_exit", "opt_after_diff_exit",
                "src_before_diff_exit", "src_after_diff_exit"):
        check(f"restore-check {key}=0", rc_kv.get(key) == "0", rc_kv.get(key, ""))
    for key in ("opt_before_status_empty", "opt_after_status_empty",
                "src_before_status_empty", "src_after_status_empty"):
        check(f"restore-check {key}=1", rc_kv.get(key) == "1", rc_kv.get(key, ""))
    for name in ("upstream-before.diff", "upstream-after.diff"):
        p = results / name
        check(f"{name} exists and is empty", p.is_file() and p.stat().st_size == 0)

    runs = {}
    for smp in SMP_LIST:
        raw_path = results / f"run-cp{smp}.log"
        probe_path = results / f"cost-probe-cp{smp}.log"
        check(f"cp{smp} raw log exists", raw_path.is_file())
        check(f"cp{smp} probe log exists", probe_path.is_file())
        raw = raw_path.read_text() if raw_path.is_file() else ""
        lines, tags, meta, base, ecall, timer, dev, done = parse_probe_file(probe_path)
        check(f"cp{smp} probe log has the 6 data tags",
              all(f"XO030_{n}" in tags for n in
                  ("META", "BASE", "ECALL", "TIMER", "DEV", "DONE")),
              str(sorted(tags)))
        for line in lines:
            check(f"cp{smp} raw log contains probe line verbatim", line in raw)
        check(f"cp{smp} boot log has shell prompt and ls list",
              "$ ls" in raw and "costprobe      2" in raw)
        check(f"cp{smp} session-end echo succeeded",
              "$ echo xo030-session-end" in raw and "exec " not in raw and "failed" not in raw)
        check(f"cp{smp} raw log has no panic", "panic" not in raw)
        harts = [int(m) for m in re.findall(r"^hart (\d+) starting$", raw, re.M)]
        check(f"cp{smp} secondary harts match -smp",
              sorted(harts) == list(range(1, smp)), str(harts))
        err_path = results / f"run-cp{smp}.qemu.err"
        err = err_path.read_text() if err_path.is_file() else ""
        check(f"cp{smp} qemu.err only has SIGTERM notice",
              "terminating on signal 15" in err and len(err.splitlines()) == 1)
        runs[smp] = dict(raw=raw, meta=meta, base=base, ecall=ecall, timer=timer,
                         dev=dev, done=done)

    # -------- per-run numeric checks --------
    for smp in SMP_LIST:
        r = runs[smp]
        check(f"cp{smp} meta pid=4", dec(r["meta"], "pid") == 4, r["meta"].get("pid", ""))

        # baseline rdcycle pair
        b = r["base"]
        check(f"cp{smp} base n", dec(b, "n") == N_ECALL)
        b_sum, b_mn, b_mx = hexv(b, "sum"), hexv(b, "min"), hexv(b, "max")
        b_avg = avg(b_sum, N_ECALL)
        check(f"cp{smp} base sum>0", b_sum > 0)
        check(f"cp{smp} base avg within [min,max]", b_mn <= b_avg <= b_mx,
              f"avg={b_avg:.1f} min={b_mn} max={b_mx}")
        check(f"cp{smp} base avg plausible (100..2000)", 100 <= b_avg <= 2000,
              f"{b_avg:.1f}")

        # ecall
        e = r["ecall"]
        check(f"cp{smp} ecall n", dec(e, "n") == N_ECALL)
        check(f"cp{smp} ecall bad=0", dec(e, "bad") == 0)
        check(f"cp{smp} ecall kernel count==n", hexv(e, "k_count") == N_ECALL,
              str(hexv(e, "k_count")))
        u_sum, u_mn, u_mx = hexv(e, "user_sum"), hexv(e, "user_min"), hexv(e, "user_max")
        k_sum, k_mn, k_mx = hexv(e, "k_sum"), hexv(e, "k_min"), hexv(e, "k_max")
        u_avg, k_avg = avg(u_sum, N_ECALL), avg(k_sum, N_ECALL)
        group_ok(f"cp{smp} ecall user", 0, N_ECALL, u_sum, u_mn, u_mx)
        group_ok(f"cp{smp} ecall kernel", 0, N_ECALL, k_sum, k_mn, k_mx)
        check(f"cp{smp} ecall kernel avg > 10x baseline avg", k_avg > 10 * b_avg,
              f"k={k_avg:.1f} base={b_avg:.1f}")
        check(f"cp{smp} ecall user avg > kernel avg (round trip includes kernel span)",
              u_avg > k_avg, f"user={u_avg:.1f} k={k_avg:.1f}")
        check(f"cp{smp} ecall user_min > 10x base_min", u_mn > 10 * b_mn)

        # timer
        t = r["timer"]
        ticks = dec(t, "ticks")
        check(f"cp{smp} timer ticks in 20..45", 20 <= ticks <= 45, str(ticks))
        tuc, tus, tumn, tumx = (hexv(t, k) for k in
                                 ("ut_count", "ut_sum", "ut_min", "ut_max"))
        tkc, tks, tkmn, tkmx = (hexv(t, k) for k in
                                 ("kt_count", "kt_sum", "kt_min", "kt_max"))
        ckc, cks, ckmn, ckmx = (hexv(t, k) for k in
                                 ("clock_count", "clock_sum", "clock_min", "clock_max"))
        group_ok(f"cp{smp} timer user", 0, tuc, tus, tumn, tumx)
        group_ok(f"cp{smp} timer kernel", 0, tkc, tks, tkmn, tkmx)
        group_ok(f"cp{smp} clockintr body", 0, ckc, cks, ckmn, ckmx)
        check(f"cp{smp} timer usertrap count >= 15", tuc >= 15, str(tuc))
        check(f"cp{smp} timer traps == clockintr body calls",
              tuc + tkc == ckc, f"ut={tuc} kt={tkc} clock={ckc}")
        check(f"cp{smp} timer trap cycles exceed body cycles",
              tus + tks > cks, f"ut={tus} kt={tks} clock={cks}")
        check(f"cp{smp} ticks <= all timer traps", ticks <= ckc)
        if smp == 1:
            check("cp1 timer kerneltrap count == 0", tkc == 0, str(tkc))
            check("cp1 timer kerneltrap fields zero", tks == 0 and tkmn == 0 and tkmx == 0)
        else:
            check(f"cp{smp} timer kerneltrap count > 0", tkc > 0, str(tkc))

        # device (UART)
        d = r["dev"]
        got = dec(d, "got")
        check(f"cp{smp} dev got 17 bytes (16 letters + newline)", got == 17, str(got))
        duc, dus, dumn, dumx = (hexv(d, k) for k in
                                 ("ut_count", "ut_sum", "ut_min", "ut_max"))
        dkc, dks, dkmn, dkmx = (hexv(d, k) for k in
                                 ("kt_count", "kt_sum", "kt_min", "kt_max"))
        urc, urs, urmn, urmx = (hexv(d, k) for k in
                                 ("uart_count", "uart_sum", "uart_min", "uart_max"))
        vic, vis = hexv(d, "virtio_count"), hexv(d, "virtio_sum")
        group_ok(f"cp{smp} dev user", 0, duc, dus, dumn, dumx)
        group_ok(f"cp{smp} dev kernel", 0, dkc, dks, dkmn, dkmx)
        group_ok(f"cp{smp} uartintr body", 0, urc, urs, urmn, urmx)
        check(f"cp{smp} uartintr count == 2*got (RX + echo TX)",
              urc == 2 * got, f"uart={urc} got={got}")
        check(f"cp{smp} virtio body count == 0 (no disk I/O in phase)",
              vic == 0 and vis == 0)
        dev_total = duc + dkc
        check(f"cp{smp} device trap count >= uartintr calls",
              dev_total >= urc + vic, f"dev={dev_total} uart={urc}")
        check(f"cp{smp} device trap cycles exceed uartintr body cycles",
              dus + dks > urs, f"dev={dus + dks} uart={urs}")
        if smp == 1:
            check("cp1 device kerneltrap count == 0", dkc == 0, str(dkc))
            check("cp1 device usertrap count == uartintr calls", duc == urc,
                  f"ut={duc} uart={urc}")
        else:
            check(f"cp{smp} device kerneltrap count > 0", dkc > 0, str(dkc))
        check(f"cp{smp} done bad=0", dec(r["done"], "bad") == 0)

    # -------- cross-run checks --------
    t1, t2, t4 = (runs[s]["timer"] for s in SMP_LIST)
    kt1, kt2, kt4 = (hexv(t, "kt_count") for t in (t1, t2, t4))
    ut1, ut2, ut4 = (hexv(t, "ut_count") for t in (t1, t2, t4))
    check("timer kt_count grows with -smp: cp1 < cp2 < cp4",
          kt1 < kt2 < kt4, f"{kt1},{kt2},{kt4}")
    check("cp4 timer kt_count > 2x cp2", kt4 > 2 * kt2, f"{kt4} vs {kt2}")
    check("timer ut_count stays within 10 across smp",
          max(ut1, ut2, ut4) - min(ut1, ut2, ut4) <= 10, f"{ut1},{ut2},{ut4}")

    d1, d2, d4 = (runs[s]["dev"] for s in SMP_LIST)
    dtot = [hexv(d, "ut_count") + hexv(d, "kt_count") for d in (d1, d2, d4)]
    uart = [hexv(d, "uart_count") for d in (d1, d2, d4)]
    check("uartintr call count identical across smp runs", uart[0] == uart[1] == uart[2],
          str(uart))
    check("device trap total grows with -smp", dtot[0] < dtot[1] < dtot[2], str(dtot))
    extras = [dtot[i] - uart[i] for i in range(3)]
    check("cp1 has no unattributed device traps", extras[0] == 0, str(extras))
    check("cp2/cp4 have positive unattributed device traps (recorded boundary)",
          extras[1] > 0 and extras[2] > 0, str(extras))

    # -------- summary --------
    if failures:
        print(f"\n{len(failures)} FAILURES / {checks} CHECKS")
        return 1
    print(f"\nALL {checks} CHECKS PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
