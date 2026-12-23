#!/usr/bin/env python3
"""Independent verification of the XO-045 xv6 file descriptor experiment."""

import re
import sys
from pathlib import Path

FIELDS = [
    "filealloc", "filedup", "close_dec", "close_last",
    "fdalloc", "bad_fd", "read_calls", "read_bytes",
    "write_calls", "write_bytes", "ofile_used", "refsum",
]

# Cumulative deltas from the s0_start baseline, derived from kernel/file.c,
# kernel/sysfile.c and kernel/proc.c fork() semantics (not fitted to output).
# write_calls/write_bytes are checked separately from console printf characters.
EXPECTED_DELTA = {
    "s0_start":         [0, 0, 0, 0, 0, 0, 0,  0, None, None,  0,  0],
    "s1_after":         [1, 1, 1, 1, 2, 0, 3, 40, None, None,  0,  0],
    "s2_child_closed":  [2, 5, 5, 1, 3, 0, 3, 40, None, None,  1,  1],
    "s2_parent_closed": [2, 5, 5, 2, 3, 0, 4, 44, None, None,  0,  0],
    "s3_bad_fd":        [2, 5, 5, 2, 3, 4, 4, 44, None, None,  0,  0],
    "s4_pipe_done":     [4, 5, 5, 4, 5, 4, 5, 46, None, None,  0,  0],
}

EXPECTED_LINES = [
    "XO045_S1_FDS fd=3 fd2=4",
    "XO045_S1_READ1 r=16 data=xv6 is a re-impl",
    "XO045_S1_READ2 r=16 data=ementation of De",
    "XO045_S1_READ3 r=8 data=nnis Rit",
    "XO045_S2_READ r=4 data=xv6 ",
    "XO045_S3_BAD read=-1 write=-1 dup=-1 close=-1",
    "XO045_S4_PIPE w=2 r=2 data=OK",
    "XO045_DONE",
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
    probe = (root / "fdprobe.log").read_text()
    run = (root / "run1.log").read_text()
    restore = (root / "restore-check.txt").read_text()
    commit = (root / "commit.txt").read_text().strip()

    check("XO045_ENV_BEGIN" in env and "XO045_ENV_END" in env, "environment markers")
    check("source_commit=fa2ddcb7ca87a77af579380a6eafd5aff163b44f" in env, "env commit")
    check(commit == "fa2ddcb7ca87a77af579380a6eafd5aff163b44f", "commit.txt")
    check("fdstat_refsum(void)" in snap, "fdstat_refsum in source snapshot")
    check("fdstat_close_dec++" in snap and "fdstat_close_last++" in snap,
          "refcount branch counters in source snapshot")
    check("[SYS_fdstat]  = sys_fdstat," in snap, "syscall table entry")
    check("$U/_fdprobe\\" in snap, "UPROGS entry")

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
    check(probe.count("XO045_DONE") == 1, "single XO045_DONE")
    check("XO045_FDSTAT_FAIL" not in run, "no fdstat failure")

    lines = probe.splitlines()
    parsed = {}
    snap_line_idx = []
    for idx, line in enumerate(lines):
        m = re.match(r"^XO045_SNAP (\S+)(.*)$", line)
        if not m:
            continue
        tag = m.group(1)
        kv = dict(re.findall(r"(\w+)=(\d+)", m.group(2)))
        check(list(kv.keys()) == FIELDS, f"{tag}: field order/count")
        parsed[tag] = [int(kv[f]) for f in FIELDS]
        snap_line_idx.append((tag, idx))

    check(set(parsed.keys()) == set(EXPECTED_DELTA.keys()), "all 6 snapshots present")
    if "s0_start" in parsed and len(snap_line_idx) == len(EXPECTED_DELTA):
        base = parsed["s0_start"]
        check(base[FIELDS.index("ofile_used")] >= 3, "baseline has at least 3 fds")
        check(base[FIELDS.index("refsum")] >= base[FIELDS.index("ofile_used")],
              "refsum >= ofile_used")
        console_cum = 0
        for i, (tag, idx) in enumerate(snap_line_idx):
            want = EXPECTED_DELTA[tag]
            got = [parsed[tag][j] - base[j] for j in range(len(FIELDS))]
            for j in range(len(FIELDS)):
                if want[j] is not None:
                    check(got[j] == want[j], f"{tag} delta {FIELDS[j]}: expected {want[j]}, got {got[j]}")
            # xv6 user/printf.c putc() calls write(1, &c, 1) per character.
            # Snapshot k prints its own line AFTER reading counters, so that line
            # contributes to the next interval. Pipe "OK" adds 1 call / 2 bytes.
            if i > 0:
                prev_idx = snap_line_idx[i - 1][1]
                console_cum += sum(len(lines[t]) + 1 for t in range(prev_idx, idx))
            pipe_calls = 1 if tag == "s4_pipe_done" else 0
            pipe_bytes = 2 if tag == "s4_pipe_done" else 0
            check(got[8] == console_cum + pipe_calls,
                  f"{tag} write_calls: expected {console_cum + pipe_calls}, got {got[8]}")
            check(got[9] == console_cum + pipe_bytes,
                  f"{tag} write_bytes: expected {console_cum + pipe_bytes}, got {got[9]}")

    # Independent semantic invariants.
    if "s1_after" in parsed and "s0_start" in parsed:
        b, a = parsed["s0_start"], parsed["s1_after"]
        check(a[7] - b[7] == 40, "shared offset: 16+16+8 = 40 bytes")
        check(a[0] - b[0] == a[3] - b[3], "S1 allocated file freed once")
        check(a[11] == b[11], "S1 refsum returns to baseline")
    if "s2_child_closed" in parsed and "s0_start" in parsed:
        b, a = parsed["s0_start"], parsed["s2_child_closed"]
        check(a[11] == b[11] + 1, "child close left parent's ref alive")
        check(a[1] - b[1] == 5, "fork() filedup for 4 open fds + dup in S1")
        check(a[2] - b[2] == 5, "child close(fd) + 3 closes on child exit + S1 close")
    if "s4_pipe_done" in parsed and "s0_start" in parsed:
        b, a = parsed["s0_start"], parsed["s4_pipe_done"]
        check(a[0] - b[0] == a[3] - b[3] == 4, "all 4 allocated struct file freed")
        check(a[4] - b[4] == 5, "5 fdalloc calls")
        check(a[10] == b[10] and a[11] == b[11], "final fd table and refsum restored")

    print(f"checks={checks} errors={len(errors)}")
    for e in errors:
        print("FAIL:", e)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
