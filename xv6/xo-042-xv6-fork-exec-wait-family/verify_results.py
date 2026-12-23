#!/usr/bin/env python3
"""Offline verification of XO-042 fork/exec/wait/exit lifecycle counters."""
import hashlib
import re
import sys
from pathlib import Path

# 17 counters:
# 0 fork, 1 fork_fail, 2 exec, 3 exec_ok, 4 exec_fail, 5 exec_arg_fail,
# 6 wait, 7 wait_reaped, 8 wait_nokid, 9 exit,
# 10 last_fork_pid, 11 last_exec_pid, 12 last_exec_ret,
# 13 last_wait_pid, 14 last_wait_status, 15 last_exit_pid, 16 last_exit_status.
SNAP_ORDER = ["s0_start", "s1_echo", "s2_execfail", "s3_forkexit", "s4_nokid"]
UINT_MAX = 4294967295
checks = 0
errors = []


def check(cond, msg):
    global checks
    checks += 1
    if not cond:
        errors.append(msg)


def deltas(a, b, n=10):
    return [b[i] - a[i] for i in range(n)]


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    lines = (out / "fktprobe.log").read_text().splitlines()
    snaps = {}
    for line in lines:
        m = re.fullmatch(r"XO042_SNAP (\S+) ((?:\d+ )*\d+)", line)
        if m:
            vals = [int(x) for x in m.group(2).split()]
            check(len(vals) == 17, f"{m.group(1)}: expected 17 counters, got {len(vals)}")
            if len(vals) == 17:
                snaps[m.group(1)] = vals

    check(list(snaps.keys()) == SNAP_ORDER,
          f"snapshot order mismatch: {list(snaps.keys())}")
    if len(snaps) != len(SNAP_ORDER):
        print(f"checks={checks} errors={len(errors) + 1}")
        print("FAIL: missing snapshots")
        return 1

    s0, s1, s2, s3, s4 = (snaps[k] for k in SNAP_ORDER)

    # Structural invariants that must hold in every snapshot.
    for name, v in snaps.items():
        fork, fork_fail, ex, ok, fail, argfail, wait, reaped, nokid, exx = v[:10]
        check(fork_fail == 0, f"{name}: fork_fail {fork_fail} != 0")
        check(ok + fail == ex, f"{name}: exec_ok+exec_fail != exec")
        check(argfail <= fail, f"{name}: exec_arg_fail > exec_fail")
        check(reaped <= wait, f"{name}: wait_reaped > wait")
        check(nokid <= wait, f"{name}: wait_nokid > wait")
        check(fail <= fork, f"{name}: exec_fail > fork")
        # Every exit so far was reaped promptly (snapshots are taken after wait returns).
        check(exx == reaped, f"{name}: exit {exx} != wait_reaped {reaped}")
        # Exec return / status fields fit in 32-bit.
        check(0 <= v[12] <= UINT_MAX, f"{name}: last_exec_ret out of uint range")

    for a, b in zip(SNAP_ORDER, SNAP_ORDER[1:]):
        x, y = snaps[a], snaps[b]
        for i in range(10):
            check(y[i] >= x[i], f"{a}->{b}: counter {i} decreased ({x[i]} -> {y[i]})")

    # --- S0 baseline: shell history before the probe (driver ran `ls` first). ---
    # init forks sh (fork 1, pid 2) -> sh forks ls (fork 2, pid 3) -> ls exits(0),
    # sh reaps it -> sh forks fktprobe (fork 3, pid 4, argc=1).
    # wait calls: init's blocked wait (1), sh's wait for ls (2), sh's wait for
    # fktprobe still blocked (3). Only the ls child has been reaped (1).
    check(s0[0] == 3, f"S0: fork {s0[0]} != 3")
    check(s0[1] == 0, "S0: fork_fail != 0")
    check(s0[2] == 3 and s0[3] == 3 and s0[4] == 0 and s0[5] == 0,
          f"S0: exec fields {s0[2:6]} unexpected")
    check(s0[6] == 3 and s0[7] == 1 and s0[8] == 0,
          f"S0: wait fields {s0[6:9]} unexpected")
    check(s0[9] == 1, f"S0: exit {s0[9]} != 1")
    check(s0[10] == 4, f"S0: last_fork_pid {s0[10]} != 4")
    check(s0[11] == 4, f"S0: last_exec_pid {s0[11]} != 4")
    check(s0[12] == 1, f"S0: last_exec_ret {s0[12]} != 1 (fktprobe argc)")
    check(s0[13] == 3 and s0[14] == 0, f"S0: last_wait {s0[13:15]} != (3,0)")
    check(s0[15] == 3 and s0[16] == 0, f"S0: last_exit {s0[15:17]} != (3,0)")
    # Pre-history: init->sh, sh->ls, sh->fktprobe all exec'd successfully.
    check(s0[0] == s0[2] == s0[3], "S0: fork/exec/exec_ok should all be 3")

    # --- S1: fork -> child execs echo -> wait reaps (pid 5). ---
    check(deltas(s0, s1) == [1, 0, 1, 1, 0, 0, 1, 1, 0, 1],
          f"S1 deltas {deltas(s0, s1)} unexpected")
    check(s1[10] == 5, f"S1: last_fork_pid {s1[10]} != 5")
    check(s1[11] == 5, f"S1: last_exec_pid {s1[11]} != 5 (exec keeps pid)")
    check(s1[12] == 2, f"S1: last_exec_ret {s1[12]} != 2 (echo argc)")
    check(s1[13] == 5 and s1[14] == 0, f"S1: last_wait {s1[13:15]} != (5,0)")
    check(s1[15] == 5 and s1[16] == 0, f"S1: last_exit {s1[15:17]} != (5,0)")
    check("XO042_ECHO_CHILD" in lines, "S1: echo child output missing")
    check("XO042_S1_WAIT pid=5 forkpid=5 status=0" in lines, "S1: wait line mismatch")
    check("XO042_S1_EXEC_FAILED" not in lines, "S1: child exec should succeed")
    # The child's pid survives exec (fork pid == exec pid == exit pid == wait pid).
    check(s1[10] == s1[11] == s1[13] == s1[15], "S1: pid bookkeeping across exec broken")

    # --- S2: fork pid 6 -> exec("nosuch") fails in kexec -> exit(7) -> wait. ---
    check(deltas(s1, s2) == [1, 0, 1, 0, 1, 0, 1, 1, 0, 1],
          f"S2 deltas {deltas(s1, s2)} unexpected")
    check(s2[10] == 6, f"S2: last_fork_pid {s2[10]} != 6")
    check(s2[11] == 6, f"S2: last_exec_pid {s2[11]} != 6")
    check(s2[12] == UINT_MAX, f"S2: last_exec_ret {s2[12]} != -1(u32)")
    check(s2[13] == 6 and s2[14] == 7, f"S2: last_wait {s2[13:15]} != (6,7)")
    check(s2[15] == 6 and s2[16] == 7, f"S2: last_exit {s2[15:17]} != (6,7)")
    check("XO042_S2_CHILD exec=-1" in lines, "S2: child exec result line missing")
    check("XO042_S2_WAIT pid=6 forkpid=6 status=7" in lines, "S2: wait line mismatch")
    # kexec-path failure (missing file) only bumps exec_fail, not exec_arg_fail.
    check(s2[4] == 1 and s2[5] == 0, "S2: exec_fail=1/exec_arg_fail=0 expected")
    # xv6 raw status: exit(7) shows up as status 7 without <<8 encoding.
    check(s2[14] == 7 and s2[16] == 7, "S2: raw status 7 should pass through")

    # --- S3: fork pid 7 -> child exits(0) with no exec -> wait. ---
    # Fork runs but exec counters must stay frozen.
    check(deltas(s2, s3) == [1, 0, 0, 0, 0, 0, 1, 1, 0, 1],
          f"S3 deltas {deltas(s2, s3)} unexpected")
    check(s3[10] == 7, f"S3: last_fork_pid {s3[10]} != 7")
    check(s3[11] == 6 and s3[12] == UINT_MAX,
          f"S3: exec fields {s3[11:13]} should stay frozen at (6,-1)")
    check(s3[13] == 7 and s3[14] == 0, f"S3: last_wait {s3[13:15]} != (7,0)")
    check(s3[15] == 7 and s3[16] == 0, f"S3: last_exit {s3[15:17]} != (7,0)")
    check("XO042_S3_WAIT pid=7 forkpid=7 status=0" in lines, "S3: wait line mismatch")
    check(s3[2] == s2[2], "S3: exec count changed without an exec call")

    # --- S4: wait() with no children returns -1; only wait/nokid advance. ---
    check(deltas(s3, s4) == [0, 0, 0, 0, 0, 0, 1, 0, 1, 0],
          f"S4 deltas {deltas(s3, s4)} unexpected")
    check(s4[8] == 1, f"S4: wait_nokid {s4[8]} != 1")
    check("XO042_S4_WAIT ret=-1" in lines, "S4: wait should return -1")
    # A failed wait must not clobber last_wait_* / last_exit_*.
    check(s4[13] == 7 and s4[14] == 0, f"S4: last_wait {s4[13:15]} should stay (7,0)")
    check(s4[15] == 7 and s4[16] == 0, f"S4: last_exit {s4[15:17]} should stay (7,0)")

    # --- Derived identities. ---
    check(s1[6] - s0[6] == 1 and s2[6] - s1[6] == 1 and
          s3[6] - s2[6] == 1 and s4[6] - s3[6] == 1,
          "one wait() call per scenario expected")
    check(s2[2] - s0[2] == 2 and s3[2] == s2[2] and s4[2] == s3[2],
          "exec total should be 5 from S3 on")
    check(s4[0] == 6 and s4[2] == 5, "final fork/exec totals != 6/5")
    check(s4[9] == 4 and s4[7] == 4, "final exit/wait_reaped totals != 4/4")

    check("XO042_DONE" in lines, "missing XO042_DONE")
    check(not any("XO042_SNAP_FAIL" in l for l in lines), "unexpected snap fail")

    snap_lines = (out / "source-snapshot.txt").read_text().splitlines()
    for label, path in (("patch_sha256=", "xv6-fktstat.patch"),
                        ("fktprobe_c_sha256=", "fktprobe.c")):
        want = next((l.split("=", 1)[1] for l in snap_lines if l.startswith(label)), None)
        got = hashlib.sha256((Path(__file__).parent / path).read_bytes()).hexdigest()
        check(want == got, f"{label} mismatch: {got} != {want}")
    restore = dict(l.split("=", 1) for l in (out / "restore-check.txt").read_text().splitlines() if "=" in l)
    for k in ("opt_before_diff_exit", "opt_after_diff_exit", "src_before_diff_exit", "src_after_diff_exit"):
        check(restore.get(k) == "0", f"restore {k} != 0")
    for k in ("opt_before_status_empty", "opt_after_status_empty", "src_before_status_empty", "src_after_status_empty"):
        check(restore.get(k) == "1", f"restore {k} != 1")
    check((out / "upstream-before.diff").stat().st_size == 0, "upstream-before.diff not empty")
    check((out / "upstream-after.diff").stat().st_size == 0, "upstream-after.diff not empty")
    snap_txt = (out / "source-snapshot.txt").read_text()
    for marker in ("SYS_fktstat 33", "fktstat_fork++", "fktstat_fork_fail++",
                   "fktstat_wait++", "fktstat_wait_reaped++", "fktstat_wait_nokid++",
                   "fktstat_exit++", "fktstat_exec++", "fktstat_exec_ok++",
                   "fktstat_exec_fail++", "fktstat_exec_arg_fail++",
                   "uint vals[17];", "[SYS_fktstat] = sys_fktstat",
                   "extern uint fktstat_exec"):
        check(marker in snap_txt, f"source-snapshot marker missing: {marker}")
    env = (out / "environment.log").read_text()
    check("source_commit=fa2ddcb7ca87a77af579380a6eafd5aff163b44f" in env,
          "environment source_commit mismatch")
    check("qemu_machine=virt memory_mib=128 smp=1" in env,
          "environment qemu config mismatch")

    print(f"checks={checks} errors={len(errors)}")
    for e in errors[:30]:
        print("FAIL:", e)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
