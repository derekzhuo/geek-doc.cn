#!/usr/bin/env python3
"""Offline verification of XO-032 allocproc slot scan & pid allocation."""
import hashlib
import re
import sys
from pathlib import Path

# 10 counters from SYS_allocstat:
# 0 calls, 1 scan, 2 hit, 3 pid, 4 trapframe, 5 pagetable,
# 6 fail, 7 last_slot, 8 last_pid, 9 self_pid.
NPROC = 64
SNAP_ORDER = [
    "s0_start", "s1_w0", "s1_w1", "s1_w2", "s1_w3",
    "s2_two_alive", "s2_after", "s3_reuse",
]
checks = 0
errors = []


def check(cond, msg):
    global checks
    checks += 1
    if not cond:
        errors.append(msg)


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    lines = (out / "allocprobe.log").read_text().splitlines()
    snaps = {}
    for line in lines:
        m = re.fullmatch(r"XO032_SNAP (\S+) ((?:\d+ )*\d+)", line)
        if m:
            vals = [int(x) for x in m.group(2).split()]
            check(len(vals) == 10, f"{m.group(1)}: expected 10 counters, got {len(vals)}")
            if len(vals) == 10:
                snaps[m.group(1)] = vals

    check(list(snaps.keys()) == SNAP_ORDER,
          f"snapshot order mismatch: {list(snaps.keys())}")

    # Structural invariants derived from allocproc():
    # one calls++ per entry; one scan++ per probed proc slot; one hit++ per
    # UNUSED slot; pid / trapframe / pagetable increment once per found path;
    # fail++ only on exhaustion or kalloc/proc_pagetable failure.
    for name, v in snaps.items():
        calls, scan, hit, pid, tf, pt, fail, last_slot, last_pid, self_pid = v
        check(hit == calls, f"{name}: hit {hit} != calls {calls}")
        check(pid == calls, f"{name}: pid {pid} != calls {calls}")
        check(tf == calls, f"{name}: trapframe {tf} != calls {calls}")
        check(pt == calls, f"{name}: pagetable {pt} != calls {calls}")
        check(fail == 0, f"{name}: allocproc failures detected ({fail})")
        check(last_pid == calls,
              f"{name}: last_pid {last_pid} != calls {calls} (monotonic nextpid)")
        check(0 <= last_slot < NPROC, f"{name}: last_slot {last_slot} out of range")
        check(scan >= calls, f"{name}: scan {scan} < calls {calls}")
        check(self_pid == 4, f"{name}: self_pid {self_pid} != 4")

    start = snaps.get("s0_start")
    if start:
        # Boot allocated slots 0,1,2,2 -> 1+2+3+3 = 9 probes, last pid = self.
        check(start[0] == 4 and start[6] == 0, "s0_start: unexpected boot baseline")
        check(start[1] == 9, f"s0_start: boot scan {start[1]} != 9")
        check(start[7] == 2, f"s0_start: boot last_slot {start[7]} != 2")
        check(start[8] == start[9], "s0_start: last_pid != self_pid")

    # Per-step invariants: with dc successful allocproc calls, pid/tf/pt/hit
    # all grow by dc; with dc == 1, scan grows by last_slot+1 because the
    # scan always restarts from proc[0].
    for prev_name, cur_name in zip(SNAP_ORDER, SNAP_ORDER[1:]):
        a, b = snaps.get(prev_name), snaps.get(cur_name)
        if not (a and b):
            continue
        dc, dscan = b[0] - a[0], b[1] - a[1]
        check(b[2] - a[2] == dc, f"{cur_name}: hit delta != calls delta")
        check(b[3] - a[3] == dc, f"{cur_name}: pid delta != calls delta")
        check(b[4] - a[4] == dc, f"{cur_name}: trapframe delta != calls delta")
        check(b[5] - a[5] == dc, f"{cur_name}: pagetable delta != calls delta")
        check(b[6] - a[6] == 0, f"{cur_name}: fail changed")
        if dc == 0:
            check(dscan == 0, f"{cur_name}: scan changed without allocproc")
            check(b[7] == a[7] and b[8] == a[8],
                  f"{cur_name}: last_slot/last_pid changed without allocproc")
        elif dc == 1:
            check(dscan == b[7] + 1,
                  f"{cur_name}: scan delta {dscan} != last_slot+1 ({b[7]+1})")
        elif dc == 2:
            # Two simultaneous live children probe slots 3 then 4: 4 + 5 = 9.
            check(cur_name == "s2_two_alive",
                  f"{cur_name}: unexpected double allocproc step")
            check(dscan == 9 and b[7] == 4,
                  f"{cur_name}: scan delta {dscan} / last_slot {b[7]} != 9 / 4")

    # S1: four short-lived children reuse the first free slot (3) each time.
    for k in range(4):
        check(f"XO032_S1_REAP i={k} pid={5+k} exit=0" in lines,
              f"S1: reap line i={k} mismatch")
        v = snaps.get(f"s1_w{k}")
        if v:
            check(v[0] == 5 + k, f"s1_w{k}: calls {v[0]} != {5+k}")
            check(v[7] == 3, f"s1_w{k}: slot {v[7]} != 3 (lowest UNUSED)")
            check(v[8] == 5 + k, f"s1_w{k}: last_pid {v[8]} != {5+k}")

    # S2: two live children occupy slots 3 and 4; wait() frees both.
    check("XO032_S2_FORK i=0 pid=9" in lines, "S2: first child pid != 9")
    check("XO032_S2_FORK i=1 pid=10" in lines, "S2: second child pid != 10")
    check(snaps.get("s2_two_alive") == snaps.get("s2_after"),
          "S2: wait() must not change allocproc counters")

    # S3: reuse lowest UNUSED slot 3 after both S2 children are reaped.
    v3 = snaps.get("s3_reuse")
    if v3:
        check(v3[0] == 11 and v3[8] == 11, "S3: expected calls=last_pid=11")
        check(v3[7] == 3, f"S3: last_slot {v3[7]} != 3 (lowest UNUSED reuse)")
        check(v3[1] - (snaps.get("s2_after") or [0] * 10)[1] == 4,
              "S3: scan delta != 4")

    check("XO032_DONE" in lines, "missing XO032_DONE")
    for bad in ("XO032_SNAP_FAIL", "XO032_S1_FORK_FAIL",
                "XO032_S2_FORK_FAIL", "XO032_S3_FORK_FAIL"):
        check(not any(bad in l for l in lines), f"unexpected {bad}")
    if start and v3:
        check(v3[0] - start[0] == 7, "probe should perform exactly 7 forks")

    snap_lines = (out / "source-snapshot.txt").read_text().splitlines()
    for label, path in (("patch_sha256=", "xv6-allocstat.patch"),
                        ("allocprobe_c_sha256=", "allocprobe.c")):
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
    for marker in ("SYS_allocstat 30", "allocstat_scan++", "allocstat_last_slot = slot",
                   "xo032_allocpid", "[SYS_allocstat] = sys_allocstat"):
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
