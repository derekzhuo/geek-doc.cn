#!/usr/bin/env python3
"""Offline verifier for the xo-031 process state trace evidence pack.

Reads results/state-probe-cp1.log, results/run-cp1.log, the source snapshot
and metadata files, then independently checks the lifecycle transition
sequence and the restore evidence. Exits non-zero on any failure.
"""

import hashlib
import re
import sys
from pathlib import Path

EXPECTED_COMMIT = "fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
EXPECTED_TRANSITIONS = [
    ("UNUSED", "USED"),
    ("USED", "RUNNABLE"),
    ("RUNNABLE", "RUNNING"),
    ("RUNNING", "SLEEPING"),
    ("SLEEPING", "RUNNABLE"),
    ("RUNNABLE", "RUNNING"),
    ("RUNNING", "ZOMBIE"),
    ("ZOMBIE", "UNUSED"),
]
STATES = {"UNUSED", "USED", "SLEEPING", "RUNNABLE", "RUNNING", "ZOMBIE"}

failures = []
checks = 0


def check(name, cond, detail=""):
    global checks
    checks += 1
    if not cond:
        failures.append(f"{name}: {detail}" if detail else name)
        print(f"FAIL {name}: {detail}")
    return bool(cond)


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def parse_kv(line):
    out = {}
    for tok in line.split():
        if "=" in tok:
            k, v = tok.split("=", 1)
            out[k] = v
    return out


def main():
    results = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    pkg = results.resolve().parent
    check("results directory exists", results.is_dir(), str(results))

    commit_path = results / "commit.txt"
    check("commit.txt matches fixed commit",
          commit_path.is_file() and commit_path.read_text().strip() == EXPECTED_COMMIT)

    snap_path = results / "source-snapshot.txt"
    check("source-snapshot.txt exists", snap_path.is_file())
    snap = snap_path.read_text() if snap_path.is_file() else ""
    check("snapshot commit matches", f"commit={EXPECTED_COMMIT}" in snap)
    m_p = re.search(r"^patch_sha256=([0-9a-f]{64})$", snap, re.M)
    m_s = re.search(r"^stateprobe_c_sha256=([0-9a-f]{64})$", snap, re.M)
    patch_path = pkg / "xv6-statetrace.patch"
    probe_path = pkg / "stateprobe.c"
    check("snapshot patch sha recorded", m_p is not None)
    check("snapshot stateprobe sha recorded", m_s is not None)
    check("patch sha256 matches snapshot",
          patch_path.is_file() and m_p is not None and sha256(patch_path) == m_p.group(1))
    check("stateprobe.c sha256 matches snapshot",
          probe_path.is_file() and m_s is not None and sha256(probe_path) == m_s.group(1))
    check("snapshot diffstat 9 files 126 insertions 11 deletions",
          "9 files changed, 126 insertions(+), 11 deletions(-)" in snap)

    needles = [
        "enum procstate { UNUSED, USED, SLEEPING, RUNNABLE, RUNNING, ZOMBIE };",
        "struct pstate_event {",
        "int seq;",
        "int pid;",
        "int old;",
        "int new;",
        "pstrace_record(p->pid, old, (int)s);",
        "p->state = s;",
        "if(pstrace_n < PSTRACE_MAX){",
        "pstrace_buf[pstrace_n].seq = pstrace_seq++;",
        "acquire(&pstracelock);",
        "release(&pstracelock);",
        "initlock(&pstracelock, \"pstrace\");",
        "setstate(p, USED);",
        "setstate(p, UNUSED);",
        "setstate(p, RUNNABLE);",
        "setstate(np, RUNNABLE);",
        "setstate(p, ZOMBIE);",
        "setstate(p, RUNNING);",
        "setstate(p, SLEEPING);",
        "setstate(p, UNUSED);",
        "setstate(p, RUNNABLE);",
        "setstate(p, RUNNABLE);",
        "setstate(p, RUNNABLE);",
        "setstate(p, RUNNABLE);",
        "#define SYS_statetrace 23",
        "[SYS_statetrace] = sys_statetrace,",
        "sys_statetrace(void)",
        "if(op == 100){",
        "if(op == 200)",
        "if(op == 201)",
        "pstrace_reset();",
        "pstrace_count();",
        "pstrace_copyout(addr);",
        "copyout(myproc()->pagetable, myproc()->sz, addr + off, src + off, chunk)",
        "$U/_stateprobe",
        "int statetrace(int, uint64);",
        "entry(\"statetrace\");",
    ]
    for n in needles:
        check(f"snapshot contains {n[:52]}", n in snap)
    # setstate definition + 10 call sites appear in grep output.
    sites = [l for l in snap.replace("\r", "").splitlines() if re.match(r"^\d+:.*setstate\(", l)]
    check("snapshot setstate call sites = 11 (definition + 10 call sites)",
          len(sites) == 11, str(len(sites)))
    check("freeproc records UNUSED before clearing pid",
          re.search(r"setstate\(p, UNUSED\);\n\s*p->pid = 0;", snap) is not None)

    # -------- probe transcript --------
    probe_path_log = results / "state-probe-cp1.log"
    check("state-probe-cp1.log exists", probe_path_log.is_file())
    probe_lines = probe_path_log.read_text().splitlines() if probe_path_log.is_file() else []
    check("probe log has 8 EVT lines",
          len([l for l in probe_lines if l.startswith("XO031_EVT ")]) == 8,
          str(len(probe_lines)))
    trace = next((l for l in probe_lines if l.startswith("XO031_TRACE ")), None)
    done = next((l for l in probe_lines if l.startswith("XO031_DONE ")), None)
    check("probe log has XO031_TRACE line", trace is not None)
    check("probe log has XO031_DONE line", done is not None)
    check("probe log has no XO031_FAIL", not any(l.startswith("XO031_FAIL") for l in probe_lines))

    m = re.search(r"^XO031_TRACE n=(\d+) child=(\d+) waitstatus=(\d+)$", trace or "")
    check("XO031_TRACE parses", m is not None, str(trace))
    n = int(m.group(1)) if m else -1
    child = int(m.group(2)) if m else -1
    waitstatus = int(m.group(3)) if m else -1
    check("trace total n between 8 and 128", 8 <= n <= 128, str(n))
    check("waitstatus from child exit(7) is 7", waitstatus == 7, str(waitstatus))
    check("child pid is positive", child > 1, str(child))

    evts = []
    for l in probe_lines:
        if not l.startswith("XO031_EVT "):
            continue
        mm = re.search(r"^XO031_EVT seq=(\d+) child=(\d+) (\w+)->(\w+)$", l)
        check(f"EVT line parses: {l}", mm is not None)
        if mm:
            evts.append((int(mm.group(1)), int(mm.group(2)), mm.group(3), mm.group(4)))
    check("parsed 8 EVT lines for child", len(evts) == 8 and all(e[1] == child for e in evts))
    got_pairs = [(e[2], e[3]) for e in evts]
    check("child transition sequence matches lifecycle", got_pairs == EXPECTED_TRANSITIONS, str(got_pairs))
    check("all states in known six-state set",
          all(e[2] in STATES and e[3] in STATES for e in evts))
    check("no self transitions", all(e[2] != e[3] for e in evts))
    seqs = [e[0] for e in evts]
    check("event sequence numbers strictly increasing", all(a < b for a, b in zip(seqs, seqs[1:])), str(seqs))
    check("first observed child event has seq 0", seqs and seqs[0] == 0, str(seqs[:1]))
    check("all seq numbers below trace total n", all(s < n for s in seqs), f"max={max(seqs) if seqs else -1} n={n}")
    mm_done = re.search(r"^XO031_DONE child_events=(\d+)$", done or "")
    check("XO031_DONE parses", mm_done is not None, str(done))
    check("XO031_DONE child_events == 8", mm_done is not None and int(mm_done.group(1)) == 8)

    # -------- full serial transcript --------
    run_path = results / "run-cp1.log"
    check("run-cp1.log exists", run_path.is_file())
    run_text = run_path.read_text() if run_path.is_file() else ""
    check("run log contains every probe line verbatim",
          all(l in run_text for l in probe_lines if l.strip()))
    check("run log contains shell echo marker", "xo031-session-end" in run_text)
    check("run log lists stateprobe binary", "stateprobe" in run_text)
    check("run log has no panic", "panic" not in run_text)
    check("run log has no XO031_FAIL", "XO031_FAIL" not in run_text)
    qerr = results / "run-cp1.qemu.err"
    check("qemu.err exists", qerr.is_file())
    qerr_lines = [l for l in qerr.read_text(errors="replace").splitlines() if l.strip()] if qerr.is_file() else []
    check("qemu.err has at most 2 lines", len(qerr_lines) <= 2, str(qerr_lines))
    check("qemu.err only reports SIGTERM termination",
          all(("SIGTERM" in l or "terminat" in l) for l in qerr_lines), str(qerr_lines))

    # -------- restore and environment --------
    restore = (results / "restore-check.txt").read_text() if (results / "restore-check.txt").is_file() else ""
    check("restore-check.txt exists", (results / "restore-check.txt").is_file())
    expected_restore = {
        "commit": EXPECTED_COMMIT,
        "opt_before_diff_exit": "0",
        "opt_before_status_empty": "1",
        "opt_after_diff_exit": "0",
        "opt_after_status_empty": "1",
        "src_before_diff_exit": "0",
        "src_before_status_empty": "1",
        "src_after_diff_exit": "0",
        "src_after_status_empty": "1",
    }
    kv = parse_kv(restore)
    for k, v in expected_restore.items():
        check(f"restore {k}={v}", kv.get(k) == v, str(kv.get(k)))
    for name in ("upstream-before.diff", "upstream-after.diff"):
        p = results / name
        check(f"{name} exists and is empty", p.is_file() and p.stat().st_size == 0)
    env = (results / "environment.log").read_text() if (results / "environment.log").is_file() else ""
    check("environment.log exists", (results / "environment.log").is_file())
    for needle in ("date_utc=", "image=geek-eda:xv6", "source_commit=" + EXPECTED_COMMIT,
                   "QEMU emulator version", "riscv64-unknown-elf-gcc", "qemu_machine=virt",
                   "opt_xv6_git_diff_exit=0", "opt_xv6_status_empty=1",
                   "container_uname=", "image_id=sha256:"):
        check(f"environment contains {needle[:44]}", needle in env)

    if failures:
        print(f"FAILED {len(failures)} of {checks} checks")
        return 1
    print()
    print(f"ALL {checks} CHECKS PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
