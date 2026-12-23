#!/usr/bin/env python3
"""Offline verification of XO-037 exit/wait/reaping counters."""
import hashlib
import re
import sys
from pathlib import Path

NAMES = ["s0_start", "s1_zombies", "s1_reaped", "s2_after", "s3_orphan"]
FIELDS = ["exit", "close_fd", "iput_cwd", "reparent_calls", "reparent_children",
          "zombie", "freeproc", "wait_reaped", "wakeup_parent", "zombie_now", "used_now"]
IDX = {k: i for i, k in enumerate(FIELDS)}

EXPECTED = {
    "s0_start -> s1_zombies": {"exit": 3, "close_fd": 9, "iput_cwd": 3,
                               "reparent_children": 0, "zombie": 3, "freeproc": 0,
                               "wait_reaped": 0, "wakeup_parent": 3},
    "s1_zombies -> s1_reaped": {"exit": 0, "close_fd": 0, "iput_cwd": 0,
                                "reparent_children": 0, "zombie": 0, "freeproc": 3,
                                "wait_reaped": 3, "wakeup_parent": 0},
    "s1_reaped -> s2_after": {"exit": 1, "close_fd": 4, "iput_cwd": 1,
                              "reparent_children": 0, "zombie": 1, "freeproc": 1,
                              "wait_reaped": 1, "wakeup_parent": 1},
    "s2_after -> s3_orphan": {"exit": 2, "close_fd": 6, "iput_cwd": 2,
                              "reparent_children": 1, "zombie": 2, "freeproc": 2,
                              "wait_reaped": 2, "wakeup_parent": 2},
}

checks = 0
errors = []


def check(cond, msg):
    global checks
    checks += 1
    if not cond:
        errors.append(msg)


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    lines = (out / "reapprobe.log").read_text().splitlines()
    snaps = {}
    for line in lines:
        m = re.fullmatch(r"XO037_SNAP (\S+) ((?:\d+ )*\d+)", line)
        if m:
            vals = [int(x) for x in m.group(2).split()]
            check(len(vals) == 11, f"{m.group(1)}: expected 11 counters, got {len(vals)}")
            if len(vals) == 11:
                snaps[m.group(1)] = vals
    check(list(snaps.keys()) == NAMES, f"snapshot order {list(snaps.keys())} != {NAMES}")

    for name, v in snaps.items():
        check(v[IDX["exit"]] == v[IDX["zombie"]], f"{name}: exit != zombie")
        check(v[IDX["zombie"]] == v[IDX["freeproc"]] + v[IDX["zombie_now"]],
              f"{name}: zombie != freeproc + zombie_now")
        check(v[IDX["exit"]] == v[IDX["iput_cwd"]], f"{name}: exit != iput_cwd")
        check(v[IDX["exit"]] == v[IDX["reparent_calls"]], f"{name}: exit != reparent_calls")
        check(v[IDX["exit"]] == v[IDX["wakeup_parent"]], f"{name}: exit != wakeup_parent")
        check(v[IDX["wait_reaped"]] == v[IDX["freeproc"]], f"{name}: wait_reaped != freeproc")
        check(v[IDX["used_now"]] == v[IDX["zombie_now"]] + 3,
              f"{name}: used_now != zombie_now + 3 baseline procs")

    for a, b in zip(NAMES, NAMES[1:]):
        exp = EXPECTED[f"{a} -> {b}"]
        va, vb = snaps.get(a, [0] * 11), snaps.get(b, [0] * 11)
        for k, want in exp.items():
            got = vb[IDX[k]] - va[IDX[k]]
            check(got == want, f"{a} -> {b}: {k} delta {got} != {want}")

    text = "\n".join(lines)
    check("XO037_S2_CHILD pid=8 fd=3" in text, "S2 child fd mismatch")
    check("XO037_S2_REAP pid=8 exit=0" in text, "S2 reap mismatch")
    check("XO037_S3_CHILD pid=9 grandchild=10" in text, "S3 child/grandchild pid mismatch")
    check("XO037_S3_REAP pid=9 exit=0" in text, "S3 reap mismatch")
    check("XO037_S3_GRANDCHILD pid=10" in text, "S3 grandchild missing")
    check(lines[-1] == "XO037_DONE", "missing XO037_DONE")

    snap_lines = (out / "source-snapshot.txt").read_text().splitlines()
    for label, path in (("patch_sha256=", "xv6-reapstat.patch"),
                        ("reapprobe_c_sha256=", "reapprobe.c")):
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
    check("SYS_reapstat 28" in (out / "source-snapshot.txt").read_text(), "SYS_reapstat 28 missing")

    print(f"checks={checks} errors={len(errors)}")
    for e in errors[:30]:
        print("FAIL:", e)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
