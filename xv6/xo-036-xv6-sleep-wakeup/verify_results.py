#!/usr/bin/env python3
"""Offline verification of XO-036 sleep/wakeup counters against source-derived deltas."""
import hashlib
import re
import sys
from pathlib import Path

NAMES = [
    "s0_start", "s1_writer_sleeping", "s1_after", "s2_three_sleepers",
    "s2_after_wake", "s2_after_eof", "s3_after_reap",
]
FIELDS = [
    "prepare", "sleep_sleeping", "sleep_skip",
    "wakeup_calls", "wakeup_cleared", "wakeup_woken",
    "wakeup_max_woken", "wakeup_multi", "wakeup_no_waiter",
    "sleep_other", "sleep_pipe_w", "sleep_pipe_r", "sleep_cons", "sleep_wait",
    "wakeup_other", "wakeup_pipe_w", "wakeup_pipe_r", "wakeup_cons", "wakeup_wait",
    "woken_other", "woken_pipe_w", "woken_pipe_r", "woken_cons", "woken_wait",
]
IDX = {name: i for i, name in enumerate(FIELDS)}
TAGS = ("other", "pipe_w", "pipe_r", "cons", "wait")

# Tagged-channel deltas derived from kernel/proc.c, kernel/pipe.c and sleepprobe.c.
# Background OTHER/tick counters are checked via structural invariants instead of
# hardcoded values, because sleep_skip varies with timer-interrupt scheduling.
EXPECTED = {
    "s0_start -> s1_writer_sleeping": {
        "sleep": {"pipe_w": 1},
        "wakeup": {"pipe_r": 1},
        "woken": {},
        "max_woken": 1,
        "multi_delta": 0,
    },
    "s1_writer_sleeping -> s1_after": {
        "sleep": {"pipe_r": 1},
        "wakeup": {"pipe_w": 39, "pipe_r": 2},
        "woken": {"pipe_w": 1, "pipe_r": 1},
        "max_woken": 1,
        "multi_delta": 0,
    },
    "s1_after -> s2_three_sleepers": {
        "sleep": {"pipe_r": 3},
        "wakeup": {},
        "woken": {},
        "max_woken": 1,
        "multi_delta": 0,
    },
    "s2_three_sleepers -> s2_after_wake": {
        "sleep": {"pipe_r": 2},
        "wakeup": {"pipe_r": 1, "pipe_w": 1},
        "woken": {"pipe_r": 3},
        "max_woken": 3,
        "multi_delta": 1,
    },
    "s2_after_wake -> s2_after_eof": {
        "sleep": {"wait": 1},
        "wakeup": {"pipe_w": 3, "pipe_r": 1, "wait": 2},
        "woken": {"pipe_r": 2, "wait": 1},
        "max_woken": 3,
        "multi_delta": 1,
    },
    "s2_after_eof -> s3_after_reap": {
        "sleep": {"wait": 1},
        "wakeup": {"wait": 1},
        "woken": {"wait": 1},
        "max_woken": 3,
        "multi_delta": 0,
    },
}

checks = 0
errors = []


def check(cond, msg):
    global checks
    checks += 1
    if not cond:
        errors.append(msg)


def line_count(path, needle):
    return sum(1 for line in path.read_text().splitlines() if needle in line)


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    log_path = out / "sleepprobe.log"
    lines = log_path.read_text().splitlines()

    snaps = {}
    for line in lines:
        m = re.fullmatch(r"XO036_SNAP (\S+) ((?:\d+ )*\d+)", line)
        if m:
            vals = [int(x) for x in m.group(2).split()]
            check(len(vals) == 24, f"{m.group(1)}: expected 24 counters, got {len(vals)}")
            if len(vals) == 24:
                snaps[m.group(1)] = vals
    check(list(snaps.keys()) == NAMES, f"snapshot order {list(snaps.keys())} != {NAMES}")

    # Structural invariants on every snapshot.
    for name, v in snaps.items():
        check(v[IDX["prepare"]] == v[IDX["sleep_sleeping"]] + v[IDX["sleep_skip"]],
              f"{name}: prepare != sleeping + skip")
        check(sum(v[IDX[f"sleep_{t}"]] for t in TAGS) == v[IDX["sleep_sleeping"]],
              f"{name}: sleep_tag sum != sleep_sleeping")
        check(sum(v[IDX[f"wakeup_{t}"]] for t in TAGS) == v[IDX["wakeup_calls"]],
              f"{name}: wakeup_tag sum != wakeup_calls")
        check(sum(v[IDX[f"woken_{t}"]] for t in TAGS) == v[IDX["wakeup_woken"]],
              f"{name}: woken_tag sum != wakeup_woken")
        check(v[IDX["wakeup_cleared"]] == v[IDX["wakeup_woken"]] + v[IDX["sleep_skip"]],
              f"{name}: wakeup_cleared != wakeup_woken + sleep_skip")
        check(v[IDX["wakeup_woken"]] <= v[IDX["wakeup_cleared"]],
              f"{name}: woken > cleared")
        check(v[IDX["wakeup_calls"]] >= v[IDX["wakeup_no_waiter"]],
              f"{name}: wakeup_calls < no_waiter")
        check(v[IDX["wakeup_calls"]] >= v[IDX["wakeup_multi"]],
              f"{name}: wakeup_calls < multi")

    # Source-derived tagged deltas for each transition. OTHER absorbs background
    # timer/console wakeups and is checked through the sum invariants above.
    for a, b in zip(NAMES, NAMES[1:]):
        key = f"{a} -> {b}"
        exp = EXPECTED[key]
        va, vb = snaps.get(a, [0] * 24), snaps.get(b, [0] * 24)
        for kind, prefix in (("sleep", "sleep_"), ("wakeup", "wakeup_"), ("woken", "woken_")):
            for tag in TAGS[1:]:
                got = vb[IDX[prefix + tag]] - va[IDX[prefix + tag]]
                want = exp[kind].get(tag, 0)
                check(got == want, f"{key}: {kind}_{tag} delta {got} != {want}")
        check(vb[IDX["wakeup_max_woken"]] == exp["max_woken"],
              f"{key}: wakeup_max_woken {vb[IDX['wakeup_max_woken']]} != {exp['max_woken']}")
        check(vb[IDX["wakeup_multi"]] - va[IDX["wakeup_multi"]] == exp["multi_delta"],
              f"{key}: wakeup_multi delta != {exp['multi_delta']}")

    # Scenario stdout assertions.
    text = "\n".join(lines)
    check("XO036_S1_CHILD w=600" in text, "S1 child write != 600")
    check("XO036_S1_READ r=600 first=ABCD" in text, "S1 parent read mismatch")
    check("XO036_S1_REAP pid=5 exit=0" in text, "S1 reap mismatch")
    check(line_count(log_path, "XO036_S2_READER") == 3, "S2 reader count != 3")
    check("XO036_S2_WRITE w=2" in text, "S2 write != 2")
    check("XO036_S2_READER pid=6 n=2 data=OK" in text, "S2 winning reader mismatch")
    check(len(re.findall(r"XO036_S2_READER pid=[78] n=0 data=", text)) == 2,
          "S2 two EOF readers missing")
    check("XO036_S3_WAIT pid=9 status=7 exit=0" in text, "S3 wait status mismatch")
    check(lines[-1] == "XO036_DONE", "missing XO036_DONE")

    # Evidence integrity.
    patch = out / "build" / "xv6-slpstat.patch"
    probe = out / "build" / "sleepprobe.c"
    if not patch.exists():
        patch = Path(__file__).parent / "xv6-slpstat.patch"
    if not probe.exists():
        probe = Path(__file__).parent / "sleepprobe.c"
    snap_lines = (out / "source-snapshot.txt").read_text().splitlines()
    for label, path in (("patch_sha256=", patch), ("sleepprobe_c_sha256=", probe)):
        want = next((l.split("=", 1)[1] for l in snap_lines if l.startswith(label)), None)
        got = hashlib.sha256(path.read_bytes()).hexdigest()
        check(want == got, f"{label} mismatch: {got} != {want}")
    restore = dict(l.split("=", 1) for l in (out / "restore-check.txt").read_text().splitlines() if "=" in l)
    for k in ("opt_before_diff_exit", "opt_after_diff_exit", "src_before_diff_exit", "src_after_diff_exit"):
        check(restore.get(k) == "0", f"restore {k} != 0")
    for k in ("opt_before_status_empty", "opt_after_status_empty", "src_before_status_empty", "src_after_status_empty"):
        check(restore.get(k) == "1", f"restore {k} != 1")
    check((out / "upstream-before.diff").stat().st_size == 0, "upstream-before.diff not empty")
    check((out / "upstream-after.diff").stat().st_size == 0, "upstream-after.diff not empty")
    check("SYS_slpstat 26" in (out / "source-snapshot.txt").read_text(), "SYS_slpstat 26 missing")
    check("slpstat_wait_chan" in (out / "source-snapshot.txt").read_text(), "wait channel registration missing")
    check("slpstat_cons_r_chan" in (out / "source-snapshot.txt").read_text(), "console channel export missing")

    print(f"checks={checks} errors={len(errors)}")
    for e in errors[:30]:
        print("FAIL:", e)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
