#!/usr/bin/env python3
"""Offline verification of XO-034 scheduler scan/pick behavior."""
import hashlib
import re
import sys
from pathlib import Path

NPROC = 64
SNAP_ORDER = ["s0_start", "s1_live", "s1_reaped", "s2_live", "s2_reaped", "s3_idle"]
checks = 0
errors = []


def check(cond, msg):
    global checks
    checks += 1
    if not cond:
        errors.append(msg)


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    lines = (out / "schprobe.log").read_text().splitlines()
    snaps = {}
    for line in lines:
        m = re.fullmatch(r"XO034_SNAP (\S+) ((?:\d+ )*\d+)", line)
        if m:
            vals = [int(x) for x in m.group(2).split()]
            check(len(vals) == 16, f"{m.group(1)}: expected 16 counters, got {len(vals)}")
            if len(vals) == 16:
                snaps[m.group(1)] = vals

    check(list(snaps.keys()) == SNAP_ORDER,
          f"snapshot order mismatch: {list(snaps.keys())}")

    # scheduler() increments rounds at the top of each outer pass, scan once
    # per proc slot acquired, pick once per RUNNABLE swtch, and active/wfi
    # after the pass completes. At a snapshot the parent is suspended inside
    # swtch, so one outer pass is in progress:
    #   rounds == active + wfi + 1
    #   scan   == NPROC * (active + wfi) + (last_slot + 1)
    # And every pick is accounted for by slot_count[0..7] (only slots 0..5 used).
    for name, v in snaps.items():
        rounds, scan, pick, wfi, active, first, last_slot, last_pid = v[:8]
        slots = v[8:]
        check(rounds == active + wfi + 1,
              f"{name}: rounds {rounds} != active+wfi+1 ({active+wfi+1})")
        check(scan == NPROC * (active + wfi) + last_slot + 1,
              f"{name}: scan {scan} != 64*(active+wfi)+last_slot+1 "
              f"({NPROC*(active+wfi)+last_slot+1})")
        check(pick == sum(slots),
              f"{name}: pick {pick} != sum(slot_count[0..7]) ({sum(slots)})")
        check(first == 0, f"{name}: first_slot {first} != 0")
        check(last_slot == 2 and last_pid == 4,
              f"{name}: last pick should be parent slot 2 / pid 4, got {last_slot}/{last_pid}")
        check(wfi > 0, f"{name}: expected idle wfi rounds")
        check(slots[0] > 0 and slots[1] > 0 and slots[2] > 0,
              f"{name}: boot slots 0/1/2 should have been picked")
        check(slots[6] == 0 and slots[7] == 0,
              f"{name}: slots 6/7 must stay unused in this workload")

    # All counters are cumulative and must never decrease.
    for a, b in zip(SNAP_ORDER, SNAP_ORDER[1:]):
        x, y = snaps[a], snaps[b]
        for i in range(16):
            check(y[i] >= x[i], f"{a}->{b}: counter {i} decreased ({x[i]} -> {y[i]})")
        check(y[1] - x[1] == NPROC * (y[4] - x[4] + y[3] - x[3]),
              f"{a}->{b}: scan delta != 64 * completed rounds delta")

    s0, s1l, s1r, s2l, s2r, s3 = (snaps[k] for k in SNAP_ORDER)
    # init (slot 0) and sh (slot 1) sleep throughout; no new picks for them.
    check(s3[8] == s0[8] and s3[9] == s0[9],
          "slots 0/1 gained picks while init and sh were sleeping")

    # S1: three identical short-lived children in slots 3/4/5.
    for i in range(3):
        check(f"XO034_S1_FORK i={i} pid={5+i}" in lines, f"S1: fork line i={i} mismatch")
        check(f"XO034_S1_REAP i={i} pid={5+i} exit=0" in lines,
              f"S1: reap line i={i} mismatch")
    for k in (3, 4, 5):
        check(s1l[8 + k] - s0[8 + k] == 5,
              f"S1 live: slot {k} picks {s1l[8+k]-s0[8+k]} != 5")
        check(s1r[8 + k] - s1l[8 + k] == 11,
              f"S1 reaped: slot {k} picks {s1r[8+k]-s1l[8+k]} != 11")
    check(s1l[2] == sum(s1l[8:]),
          "S1: pick != sum of per-slot counters")

    # S2: children in slots 3 (pause 5) and 4 (pause 10).
    check("XO034_S2_FORK i=0 pid=8" in lines and "XO034_S2_FORK i=1 pid=9" in lines,
          "S2: fork pid mismatch")
    check(s2l[13] == s1r[13] and s2r[13] == s1r[13],
          "slot 5 must not gain picks in S2 (no third child)")
    check(s2r[12] - s2l[12] > s2r[11] - s2l[11],
          "longer-lived slot 4 child should gain more picks than slot 3 child")

    # S3: parent-only idle ticks, only slot 2 gains picks.
    for k in (0, 1, 3, 4, 5, 6, 7):
        check(s3[8 + k] == s2r[8 + k],
              f"S3: slot {k} gained picks without a runnable child")
    check(s3[10] - s2r[10] == 3,
          f"S3: parent slot 2 picks {s3[10]-s2r[10]} != 3 (one per pause)")

    check("XO034_DONE" in lines, "missing XO034_DONE")
    for bad in ("XO034_SNAP_FAIL", "XO034_S1_FORK_FAIL", "XO034_S2_FORK_FAIL"):
        check(not any(bad in l for l in lines), f"unexpected {bad}")

    snap_lines = (out / "source-snapshot.txt").read_text().splitlines()
    for label, path in (("patch_sha256=", "xv6-schstat.patch"),
                        ("schprobe_c_sha256=", "schprobe.c")):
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
    for marker in ("SYS_schstat 31", "schstat_rounds++", "schstat_scan++",
                   "schstat_pick++", "schstat_slot_count[p - proc]++",
                   "[SYS_schstat] = sys_schstat"):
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
