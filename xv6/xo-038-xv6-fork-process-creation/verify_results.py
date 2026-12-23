#!/usr/bin/env python3
"""Offline verification of XO-038 eager fork copy cost."""
import hashlib
import re
import sys
from pathlib import Path

# 4 counters: calls, uvmcopy_pages, filedup, fail.
SIZES = [1, 8, 32, 64]
EXPECTED_COPY = [4 + n for n in SIZES]
checks = 0
errors = []


def check(cond, msg):
    global checks
    checks += 1
    if not cond:
        errors.append(msg)


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    lines = (out / "forkprobe.log").read_text().splitlines()
    snaps = {}
    for line in lines:
        m = re.fullmatch(r"XO038_SNAP (\S+) ((?:\d+ )*\d+)", line)
        if m:
            vals = [int(x) for x in m.group(2).split()]
            check(len(vals) == 4, f"{m.group(1)}: expected 4 counters, got {len(vals)}")
            if len(vals) == 4:
                snaps[m.group(1)] = vals

    need = ["s0_start"] + [f"s{k}_{s}" for k in range(4) for s in ("g", "f", "r")]
    check(list(snaps.keys()) == need, f"snapshot order mismatch: {list(snaps.keys())}")
    check(snaps.get("s0_start", [0, 0, 0, 0])[3] == 0, "baseline forkstat_fail != 0")

    for k, (n, copy_want) in enumerate(zip(SIZES, EXPECTED_COPY)):
        before = snaps.get(f"s{k}_g")
        after = snaps.get(f"s{k}_f")
        shrunk = snaps.get(f"s{k}_r")
        if before and after and shrunk:
            check(after[0] - before[0] == 1, f"k={k}: calls delta != 1")
            check(after[1] - before[1] == copy_want,
                  f"k={k}: uvmcopy_pages delta {after[1]-before[1]} != {copy_want} (4 + {n})")
            check(after[2] - before[2] == 3, f"k={k}: filedup delta != 3 (0/1/2)")
            check(after[3] == 0, f"k={k}: fork failures detected")
            check(shrunk == after, f"k={k}: shrink must not alter fork counters")
            check(f"XO038_SIZE k={k} pages={n}" in lines, f"k={k}: size marker missing")
            check(f"XO038_REAP k={k} pid={5+k} exit=0" in "\n".join(lines),
                  f"k={k}: reap line mismatch")
        if k > 0:
            prev_after = snaps.get(f"s{k-1}_f")
            cur_g = snaps.get(f"s{k}_g")
            if prev_after and cur_g:
                check(cur_g == prev_after, f"k={k}: grow must not alter fork counters")

    text = "\n".join(lines)
    check("XO038_DONE" in lines, "missing XO038_DONE")
    total = snaps.get("s3_f", [0, 0, 0, 0])[1] - snaps.get("s0_start", [0, 0, 0, 0])[1]
    check(total == sum(EXPECTED_COPY), f"total copied pages {total} != {sum(EXPECTED_COPY)}")

    snap_lines = (out / "source-snapshot.txt").read_text().splitlines()
    for label, path in (("patch_sha256=", "xv6-forkstat.patch"),
                        ("forkprobe_c_sha256=", "forkprobe.c")):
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
    check("SYS_forkstat 29" in snap_txt, "SYS_forkstat 29 missing")
    check("forkstat_uvmcopy_pages++" in snap_txt, "uvmcopy page counter missing")

    print(f"checks={checks} errors={len(errors)}")
    for e in errors[:30]:
        print("FAIL:", e)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
