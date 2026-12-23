#!/usr/bin/env python3
"""Offline verification of XO-041 syscall table dispatch & arg fetching."""
import hashlib
import re
import sys
from pathlib import Path

# 16 counters:
# 0 dispatch, 1 handled, 2 unknown, 3 argint, 4 argaddr, 5 argstr,
# 6 argstr_fail, 7 write, 8 getpid, 9 open, 10 read, 11 close,
# 12 last_wfd, 13 last_wlen, 14 last_wret, 15 last_unknown.
SNAP_ORDER = ["s0_start", "s1_write", "s2_getpid", "s3_file", "s4_badptr", "s5_unknown"]
checks = 0
errors = []


def check(cond, msg):
    global checks
    checks += 1
    if not cond:
        errors.append(msg)


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    lines = (out / "argprobe.log").read_text().splitlines()
    snaps = {}
    for line in lines:
        m = re.fullmatch(r"XO041_SNAP (\S+) ((?:\d+ )*\d+)", line)
        if m:
            vals = [int(x) for x in m.group(2).split()]
            check(len(vals) == 16, f"{m.group(1)}: expected 16 counters, got {len(vals)}")
            if len(vals) == 16:
                snaps[m.group(1)] = vals

    check(list(snaps.keys()) == SNAP_ORDER,
          f"snapshot order mismatch: {list(snaps.keys())}")

    # dispatch++ runs on entry, handled++ only after a syscall returns.
    # The snapshot call itself is in flight and earlier non-returning exit()
    # calls never increment handled, so the gap stays constant but >= 1.
    gaps = set()
    for name, v in snaps.items():
        dispatch, handled, unknown = v[0], v[1], v[2]
        gaps.add(dispatch - handled - unknown)
        check(dispatch - handled - unknown >= 1,
              f"{name}: dispatch-handled-unknown must be >= 1")
        check(handled >= 0 and unknown >= 0, f"{name}: negative counters")
        check(v[6] <= v[5], f"{name}: argstr_fail > argstr")
        check(v[12] in (1, 2), f"{name}: last write fd {v[12]} unexpected")
    check(len(gaps) == 1, f"dispatch gap changed across snapshots: {sorted(gaps)}")

    for a, b in zip(SNAP_ORDER, SNAP_ORDER[1:]):
        x, y = snaps[a], snaps[b]
        for i in range(12):
            check(y[i] >= x[i], f"{a}->{b}: counter {i} decreased ({x[i]} -> {y[i]})")

    s0, s1, s2, s3, s4, s5 = (snaps[k] for k in SNAP_ORDER)

    # Printed snapshot lines: every char is one write(1,&c,1) via printf.
    # Verify write deltas equal chars printed between captures plus explicit writes.
    line_by_snap = {}
    for line in lines:
        m = re.match(r"XO041_SNAP (\S+) ", line)
        if m:
            line_by_snap[m.group(1)] = len(line) + 1  # printf adds '\n'
    extra_print = {
        "s1_write": 0,  # ARG write counted by explicit +1 below
        "s2_getpid": 0,
        "s3_file": len("XO041_S3_FD fd=3\n"),
        "s4_badptr": len("XO041_S4_BAD ret=-1\n"),
        "s5_unknown": len("XO041_S5_UNK ret=-1 r=4\n"),
    }
    extra_syscalls = {"s1_write": 0, "s2_getpid": 3, "s3_file": 3,
                      "s4_badptr": 1, "s5_unknown": 1}
    order_prev = {"s1_write": "s0_start", "s2_getpid": "s1_write",
                  "s3_file": "s2_getpid", "s4_badptr": "s3_file",
                  "s5_unknown": "s4_badptr"}
    for cur, prev in order_prev.items():
        x, y = snaps[prev], snaps[cur]
        exp_w = line_by_snap[prev] + extra_print[cur] + (1 if cur == "s1_write" else 0)
        check(y[7] - x[7] == exp_w,
              f"{prev}->{cur}: write delta {y[7]-x[7]} != {exp_w}")
        # Each write calls argaddr(1) once, argint(2) once and argfd->argint(0) once.
        exp_argint = 2 * exp_w + (4 if cur == "s3_file" else 0) + (1 if cur == "s4_badptr" else 0)
        check(y[3] - x[3] == exp_argint,
              f"{prev}->{cur}: argint delta {y[3]-x[3]} != {exp_argint}")
        # argaddr: 1 per write + 1 per capture + extra open argstr / read argaddr.
        extra_aa = {"s3_file": 2, "s4_badptr": 1}.get(cur, 0)
        exp_argaddr = exp_w + 1 + extra_aa
        check(y[4] - x[4] == exp_argaddr,
              f"{prev}->{cur}: argaddr delta {y[4]-x[4]} != {exp_argaddr}")
        exp_dispatch = exp_w + 1 + extra_syscalls[cur]
        check(y[0] - x[0] == exp_dispatch,
              f"{prev}->{cur}: dispatch delta {y[0]-x[0]} != {exp_dispatch}")
        if cur != "s5_unknown":
            check(y[1] - x[1] == exp_dispatch,
                  f"{prev}->{cur}: handled delta {y[1]-x[1]} != {exp_dispatch}")

    # S1: the last write seen before capture is our 3-byte write to fd 1.
    check((s1[12], s1[13], s1[14]) == (1, 3, 3),
          f"S1: last write {s1[12:15]} != (1,3,3)")
    run1 = (out / "run1.log").read_text()
    check("ARGXO041_SNAP s1_write" in run1,
          "serial log should show the 3-byte ARG write before the snapshot line")
    check("unknown sys call 99" in run1,
          "unknown syscall 99 printk missing")

    # S2: three getpid calls; no other numbered syscall changes.
    check(s2[8] - s1[8] == 3, f"S2: getpid delta {s2[8]-s1[8]} != 3")
    for i in (5, 6, 9, 10, 11):
        check(s2[i] == s1[i], f"S2: counter {i} changed")
    check((s2[12], s2[13], s2[14]) == (1, 1, 1), "S2: last write should be printf char")

    # S3: open + read + close README (fd 3), one successful argstr.
    check("XO041_S3_FD fd=3" in lines, "S3: fd line mismatch")
    check(s3[9] - s2[9] == 1 and s3[10] - s2[10] == 1 and s3[11] - s2[11] == 1,
          "S3: open/read/close deltas != 1")
    check(s3[5] - s2[5] == 1 and s3[6] == s2[6],
          "S3: expected one successful argstr and no failure")

    # S4: bad path pointer fails inside fetchstr -> argstr_fail +1, open +1.
    check("XO041_S4_BAD ret=-1" in lines, "S4: open bad pointer should return -1")
    check(s4[5] - s3[5] == 1 and s4[6] - s3[6] == 1,
          "S4: argstr/argstr_fail should both advance by 1")
    check(s4[9] - s3[9] == 1, "S4: open dispatch counter should advance")
    check(s4[15] == 4294967295, "S4: last_unknown should still be -1")

    # S5: raw ecall 99 hits unknown branch; handled does not advance.
    check("XO041_S5_UNK ret=-1 r=4" in lines, "S5: unknown syscall should return -1")
    check(s5[2] - s4[2] == 1, "S5: unknown delta != 1")
    check(s5[15] == 99, f"S5: last_unknown {s5[15]} != 99")
    check(s5[1] == s4[1] + (s5[0] - s4[0]) - 1,
          "S5: handled must exclude the unknown syscall")

    check("XO041_DONE" in lines, "missing XO041_DONE")
    check(not any("XO041_SNAP_FAIL" in l for l in lines), "unexpected snap fail")

    snap_lines = (out / "source-snapshot.txt").read_text().splitlines()
    for label, path in (("patch_sha256=", "xv6-argstat.patch"),
                        ("argprobe_c_sha256=", "argprobe.c")):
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
    for marker in ("SYS_argstat 32", "argstat_dispatch++", "argstat_argint++",
                   "argstat_argaddr++", "argstat_argstr_fail++",
                   "argstat_last_wlen = (int)p->trapframe->a2",
                   "[SYS_argstat] = sys_argstat"):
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
