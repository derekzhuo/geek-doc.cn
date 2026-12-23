#!/usr/bin/env python3
"""Independent verification of the XO-044 xv6 pipe experiment results."""

import re
import sys
from pathlib import Path

FIELDS = [
    "alloc", "free",
    "write_calls", "write_bytes", "write_sleeps", "write_wakeups",
    "read_calls", "read_bytes", "read_sleeps", "read_wakeups",
    "close_write", "close_read", "last_close",
]

# Derived from kernel/pipe.c semantics on the fixed commit, not fitted to output.
EXPECTED = {
    "s1_after":         [1, 1, 1,   4, 0, 1, 1,   4, 0, 1, 1, 1, 1],
    "s2_filled":        [2, 1, 2, 516, 0, 2, 1,   4, 0, 1, 1, 1, 1],
    "s2_child_blocked": [2, 1, 3, 516, 1, 2, 1,   4, 0, 1, 1, 1, 1],
    "s2_after_wake":    [2, 1, 3, 520, 1, 3, 2,  20, 0, 2, 1, 1, 1],
    "s2_done":          [2, 2, 3, 520, 1, 3, 3, 520, 0, 3, 2, 2, 2],
    "s3_reader_closed": [3, 3, 4, 520, 1, 3, 3, 520, 0, 3, 3, 3, 3],
    "s4_writer_closed": [4, 4, 4, 520, 1, 3, 4, 520, 0, 4, 4, 4, 4],
}

EXPECTED_LINES = [
    "XO044_S1 w=4 r=4 data=abcd",
    "XO044_S2_FILL w=512",
    "XO044_S2_CHILD w=4",
    "XO044_S2_DRAIN16 r=16 data=ABCDEFGHIJKLMNOP",
    "XO044_S2_DRAIN_REST r=500",
    "XO044_S3_WRITER w=-1",
    "XO044_S4_EOF r=0",
    "XO044_DONE",
]


def main():
    root = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    errors = []
    checks = 0

    def check(cond, msg):
        nonlocal checks
        checks += 1
        if not cond:
            errors.append(msg)

    env = (root / "environment.log").read_text()
    snap = (root / "source-snapshot.txt").read_text()
    probe = (root / "pipeprobe.log").read_text()
    run = (root / "run1.log").read_text()
    restore = (root / "restore-check.txt").read_text()
    commit = (root / "commit.txt").read_text().strip()

    check("XO044_ENV_BEGIN" in env and "XO044_ENV_END" in env, "environment markers")
    check("source_commit=fa2ddcb7ca87a77af579380a6eafd5aff163b44f" in env, "env commit")
    check(commit == "fa2ddcb7ca87a77af579380a6eafd5aff163b44f", "commit.txt")
    check("#define PIPESIZE 512" in snap, "PIPESIZE 512 in source snapshot")
    check("pipestat_write_sleeps++" in snap and "pipestat_read_wakeups++" in snap,
          "counter increments in source snapshot")
    check("[SYS_pipestat] = sys_pipestat" in snap, "syscall table entry")
    check("$U/_pipeprobe\\" in snap, "UPROGS entry")

    for key, val in [
        ("opt_before_diff_exit", "0"), ("opt_before_status_empty", "1"),
        ("opt_after_diff_exit", "0"), ("opt_after_status_empty", "1"),
        ("src_before_diff_exit", "0"), ("src_before_status_empty", "1"),
        ("src_after_diff_exit", "0"), ("src_after_status_empty", "1"),
    ]:
        check(f"{key}={val}" in restore, f"restore {key}={val}")
    check((root / "upstream-before.diff").stat().st_size == 0, "upstream-before.diff empty")
    check((root / "upstream-after.diff").stat().st_size == 0, "upstream-after.diff empty")

    for line in EXPECTED_LINES:
        check(line in probe, f"log line: {line}")
    check(probe.count("XO044_DONE") == 1, "single XO044_DONE")
    check("XO044_PIPESTAT_FAIL" not in run, "no pipestat failure")

    parsed = {}
    for line in probe.splitlines():
        m = re.match(r"^XO044_SNAP (\S+)(.*)$", line)
        if not m:
            continue
        tag = m.group(1)
        kv = dict(re.findall(r"(\w+)=(\d+)", m.group(2)))
        check(list(kv.keys()) == FIELDS, f"{tag}: field order/count")
        parsed[tag] = [int(kv[f]) for f in FIELDS]

    check(set(parsed.keys()) == set(EXPECTED.keys()), "all 7 snapshots present")
    for tag, want in EXPECTED.items():
        if tag in parsed:
            check(parsed[tag] == want, f"{tag}: expected {want}, got {parsed[tag]}")

    # Independent semantic invariants.
    if "s2_done" in parsed:
        a = dict(zip(FIELDS, parsed["s2_done"]))
        check(a["write_bytes"] == a["read_bytes"] == 520, "bytes conserved across S1+S2")
        check(a["alloc"] == a["free"] == a["last_close"] == 2, "all S1+S2 pipes freed")
        check(a["write_sleeps"] == 1, "exactly one writer sleep on full pipe")
    if "s2_child_blocked" in parsed and "s2_filled" in parsed:
        b = dict(zip(FIELDS, parsed["s2_child_blocked"]))
        f = dict(zip(FIELDS, parsed["s2_filled"]))
        check(b["write_bytes"] == f["write_bytes"], "blocked child wrote zero bytes")
        check(b["write_sleeps"] == f["write_sleeps"] + 1, "blocked child slept once")
    if "s3_reader_closed" in parsed and "s2_done" in parsed:
        c = dict(zip(FIELDS, parsed["s3_reader_closed"]))
        check(c["write_calls"] == parsed["s2_done"][FIELDS.index("write_calls")] + 1,
              "S3 attempted one write")
        check(c["write_bytes"] == parsed["s2_done"][FIELDS.index("write_bytes")],
              "S3 copied zero bytes after read-end close")
    if "s4_writer_closed" in parsed:
        d = dict(zip(FIELDS, parsed["s4_writer_closed"]))
        check(d["alloc"] == d["free"] == d["last_close"] == 4, "all 4 pipes freed")
        check(d["read_sleeps"] == 0, "empty pipe with closed writer never blocks reader")

    print(f"checks={checks} errors={len(errors)}")
    for e in errors:
        print("FAIL:", e)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
