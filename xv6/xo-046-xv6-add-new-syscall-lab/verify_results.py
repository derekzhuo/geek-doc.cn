#!/usr/bin/env python3
"""Offline verification of XO-046 sysinfo syscall lab."""
import hashlib
import re
import sys
from pathlib import Path

NAMES = ["s0_start", "s1_after_grow", "s1_after_shrink", "s2_child", "s2_after_reap", "s4_after_pause"]
checks = 0
errors = []


def check(cond, msg):
    global checks
    checks += 1
    if not cond:
        errors.append(msg)


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    lines = (out / "sysinfoprobe.log").read_text().splitlines()
    snaps = {}
    for line in lines:
        m = re.fullmatch(r"XO046_SNAP (\S+) uptime=(\d+) freepages=(\d+) nproc=(\d+)", line)
        if m:
            snaps[m.group(1)] = (int(m.group(2)), int(m.group(3)), int(m.group(4)))
    check(list(snaps.keys()) == NAMES, f"snapshot order {list(snaps.keys())} != {NAMES}")

    text = "\n".join(lines)
    check("XO046_S1_GROW addr=0x0000000000004000" in text, "S1 grow addr mismatch")
    check("XO046_S1_SHRINK addr=0x000000000000C000" in text, "S1 shrink addr mismatch")
    check("XO046_S2_REAP pid=5 exit=0" in text, "S2 reap mismatch")
    check("XO046_S3_LAZY ret=0" in text, "S3 lazy page copyout should return 0")
    check("XO046_S3_BAD ret=-1" in text, "S3 TRAPFRAME copyout should return -1")
    check(lines[-1] == "XO046_DONE", "missing XO046_DONE")

    if len(snaps) == len(NAMES):
        u0, f0, n0 = snaps["s0_start"]
        u1, f1, n1 = snaps["s1_after_grow"]
        u2, f2, n2 = snaps["s1_after_shrink"]
        u3, f3, n3 = snaps["s2_child"]
        u4, f4, n4 = snaps["s2_after_reap"]
        u5, f5, n5 = snaps["s4_after_pause"]

        check(30000 < f0 < 33000, f"implausible initial freepages {f0}")
        check(n0 == 3, f"initial nproc {n0} != 3")
        check(f1 == f0 - 8, f"eager sbrk(32768) freed {f0 - f1} pages, expected 8")
        check(n1 == n0, "sbrk should not change nproc")
        check(f2 == f0, f"sbrk(-32768) should restore freepages, got {f2} vs {f0}")
        check(n2 == n0, "shrink should not change nproc")
        check(f3 == f0 - 10, f"fork consumed {f0 - f3} pages, expected 10")
        check(n3 == n0 + 1, f"child nproc {n3} != {n0 + 1}")
        check(f4 == f0, f"reap should restore freepages, got {f4} vs {f0}")
        check(n4 == n0, f"reap should restore nproc, got {n4} vs {n0}")
        check(u5 >= u0 + 15, f"uptime after pause(15) {u5} - {u0} < 15 ticks")
        check(f5 == f0, "invalid/lazy copyout snapshots should not leak pages")
        check(n5 == n0, "nproc drift at s4")
        for a, b in zip(NAMES, NAMES[1:]):
            check(snaps[b][0] >= snaps[a][0], f"uptime went backwards {a} -> {b}")

    ut = (out / "usertests.log").read_text()
    ok_lines = [l for l in ut.splitlines() if re.search(r"^test .*: OK$", l)]
    check(len(ok_lines) == 66, f"usertests OK count {len(ok_lines)} != 66")
    check("ALL TESTS PASSED" in ut, "usertests missing ALL TESTS PASSED")

    snap_lines = (out / "source-snapshot.txt").read_text().splitlines()
    for label, path in (("patch_sha256=", "xv6-sysinfo.patch"),
                        ("sysinfoprobe_c_sha256=", "sysinfoprobe.c")):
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
    check("SYS_sysinfo 27" in (out / "source-snapshot.txt").read_text(), "SYS_sysinfo 27 missing")
    check("kalloc_freepages" in (out / "source-snapshot.txt").read_text(), "kalloc_freepages missing")
    check("proc_used_count" in (out / "source-snapshot.txt").read_text(), "proc_used_count missing")

    print(f"checks={checks} errors={len(errors)}")
    for e in errors[:30]:
        print("FAIL:", e)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
