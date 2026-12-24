#!/usr/bin/env python3
"""Offline checks for the XO-043 execstat experiment (results/ directory)."""

import hashlib
import re
import sys
from pathlib import Path

NAMES = [
    "call", "path_fail", "arg_fail", "exec", "ok", "fail",
    "nofile", "short_hdr", "bad_magic", "pt_fail", "ph_read",
    "memsz_lt", "overflow", "unaligned", "seg_alloc", "loadseg",
    "stack_alloc", "arg_space", "arg_copyout", "bad_total",
    "bad_pt_free", "bad_kept_old", "commit_old_free",
    "last_bad_sz", "last_bad_pages", "last_old_pages",
    "last_new_pages", "last_argc", "cur_sz",
]
IDX = {n: i for i, n in enumerate(NAMES)}

BASELINE = [3, 0, 0, 4, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4,
            0, 0, 21, 6, 1, 24576]

LAST_FIELDS = ("last_bad_sz", "last_bad_pages", "last_old_pages",
               "last_new_pages", "last_argc")

# Per-frame deltas relative to the previous frame.
DELTAS = [
    ("f0_start", {}),
    ("f1_nofile", {"call": 1, "exec": 1, "fail": 1, "nofile": 1}),
    ("f2_badmagic", {"call": 1, "exec": 1, "fail": 1, "bad_magic": 1,
                     "bad_total": 1}),
    ("f3_shorthdr", {"call": 1, "exec": 1, "fail": 1, "short_hdr": 1,
                     "bad_total": 1}),
    ("f4_memszlt", {"call": 1, "exec": 1, "fail": 1, "memsz_lt": 1,
                    "bad_total": 1, "bad_pt_free": 1, "bad_kept_old": 1}),
    ("f5_overflow", {"call": 1, "exec": 1, "fail": 1, "overflow": 1,
                     "bad_total": 1, "bad_pt_free": 1, "bad_kept_old": 1}),
    ("f6_unaligned", {"call": 1, "exec": 1, "fail": 1, "unaligned": 1,
                      "bad_total": 1, "bad_pt_free": 1, "bad_kept_old": 1}),
    ("f7_segalloc", {"call": 1, "exec": 1, "fail": 1, "seg_alloc": 1,
                     "bad_total": 1, "bad_pt_free": 1, "bad_kept_old": 1}),
    ("f8_loadseg", {"call": 1, "exec": 1, "fail": 1, "loadseg": 1,
                    "bad_total": 1, "bad_pt_free": 1, "bad_kept_old": 1,
                    "last_bad_sz": 2345, "last_bad_pages": 1}),
    ("f9_boundary", {"call": 1, "exec": 1, "ok": 1, "commit_old_free": 1,
                     "last_old_pages": 6, "last_new_pages": 4, "last_argc": 2}),
    ("f10_argspace", {"call": 1, "exec": 1, "fail": 1, "arg_space": 1,
                      "bad_total": 1, "bad_pt_free": 1, "bad_kept_old": 1,
                      "last_bad_sz": 16384, "last_bad_pages": 4}),
    ("f11_argfail", {"call": 1, "arg_fail": 1}),
    ("f12_ok", {"call": 1, "exec": 1, "ok": 1, "commit_old_free": 1}),
]

# Scenario children that failed exec and kept running the old image.
FAILING_CHILDREN = {
    "f1_nofile": "F1", "f2_badmagic": "F2", "f3_shorthdr": "F3",
    "f4_memszlt": "F4", "f5_overflow": "F5", "f6_unaligned": "F6",
    "f7_segalloc": "F7", "f8_loadseg": "F8", "f10_argspace": "F10",
    "f11_argfail": "F11",
}
WAIT_PIDS = {
    "F1": 5, "F2": 6, "F3": 7, "F4": 8, "F5": 9, "F6": 10, "F7": 11,
    "F8": 12, "F9": 13, "F10": 14, "F11": 15, "F12": 16,
}
# After the boundary scenario commits echo, the last commit numbers are 6/4/2;
# before it they are still the probe's own exec (21 old pages, 6 new pages, argc 1).
POST_BOUNDARY = {"f9_boundary", "f10_argspace", "f11_argfail", "f12_ok"}


class Checker:
    def __init__(self):
        self.checks = 0
        self.errors = 0

    def ok(self, cond, label):
        self.checks += 1
        if not cond:
            self.errors += 1
            print(f"FAIL {label}")


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main(rdir):
    c = Checker()
    d = Path(rdir)

    # ---- provenance -------------------------------------------------------
    commit = (d / "commit.txt").read_text().strip()
    c.ok(commit == "fa2ddcb7ca87a77af579380a6eafd5aff163b44f", "commit")
    snap = (d / "source-snapshot.txt").read_text()
    c.ok(f"commit={commit}" in snap, "snapshot commit")
    c.ok(f"patch_sha256={sha256(d.parent / 'xv6-execstat.patch')}" in snap,
         "patch sha in snapshot")
    c.ok(f"execprobe_c_sha256={sha256(d.parent / 'execprobe.c')}" in snap,
         "probe sha in snapshot")
    c.ok("--- kernel/sysproc.c: sys_execstat ---" in snap, "sys_execstat section")
    c.ok("  [SYS_execstat] = sys_execstat," in snap, "syscall table entry")
    c.ok("#define SYS_execstat 34" in snap, "syscall number 34")
    c.ok("$U/_execprobe" in snap, "makefile entry")
    c.ok("execstat_bad_total++; // XO043" in snap, "bad counter site")
    c.ok("execstat_commit_old_free++; // XO043" in snap, "commit counter site")
    c.ok('entry("execstat")' in snap, "usys entry")
    sites = [ln for ln in snap.splitlines()
             if re.search(r"^\d+:\s+execstat_\w+\+\+;\s+// XO043$", ln)]
    c.ok(len(sites) == 23, f"exec.c increment sites = {len(sites)}")
    sysf_sec = snap.split("--- kernel/sysfile.c: sys_exec ---")[1].split("--- ")[0]
    sysf = [ln for ln in sysf_sec.splitlines() if "++; // XO043" in ln]
    c.ok(len(sysf) == 3, f"sysfile increment sites = {len(sysf)}")
    restore = dict(
        line.split("=", 1) for line in
        (d / "restore-check.txt").read_text().splitlines() if "=" in line
    )
    for k in ("opt_before_diff_exit", "opt_after_diff_exit",
              "src_before_diff_exit", "src_after_diff_exit"):
        c.ok(restore.get(k) == "0", f"restore {k}")
    for k in ("opt_before_status_empty", "opt_after_status_empty",
              "src_before_status_empty", "src_after_status_empty"):
        c.ok(restore.get(k) == "1", f"restore {k}")
    c.ok((d / "upstream-before.diff").stat().st_size == 0, "upstream-before.diff empty")
    c.ok((d / "upstream-after.diff").stat().st_size == 0, "upstream-after.diff empty")
    env = (d / "environment.log").read_text()
    c.ok("image=geek-eda:xv6" in env, "env image")
    c.ok("qemu=QEMU emulator version 8.2.2" in env, "env qemu")
    c.ok("source_commit=fa2ddcb7ca87a77af579380a6eafd5aff163b44f" in env, "env commit")

    # ---- parse probe log --------------------------------------------------
    log = (d / "execprobe.log").read_text().splitlines()
    frames = {}
    order = []
    frame_pos = {}
    for i, ln in enumerate(log):
        if ln.startswith("XO043_SNAP "):
            parts = ln.split()
            name = parts[1]
            vals = [int(x) for x in parts[2:]]
            c.ok(len(vals) == len(NAMES), f"{name} has {len(NAMES)} values")
            c.ok(name not in frames, f"{name} appears once")
            frames[name] = vals
            order.append(name)
            frame_pos[name] = i
    c.ok(order == [n for n, _ in DELTAS], "frame order")
    c.ok(log[0].startswith("XO043_CRAFT echo phoff=64 phnum=3 ptload_index=1 "
                           "memsz=2345 filesz=2345 vaddr=0"), "craft line")
    c.ok("XO043_CRAFT bad ELF copies ready" in log, "craft ready")
    c.ok(log[-1] == "XO043_DONE", "done last")
    c.ok(not any("CRAFT" in x and ("failed" in x or "not a loadable" in x)
                 for x in log), "no craft failure")

    # ---- expected frames from baseline + deltas ----------------------------
    exp = list(BASELINE)
    for name, delta in DELTAS:
        for k, v in delta.items():
            if k in LAST_FIELDS:
                exp[IDX[k]] = v
            else:
                exp[IDX[k]] += v
        got = frames.get(name)
        for i, n in enumerate(NAMES):
            c.ok(got is not None and got[i] == exp[i], f"{name}.{n} = {exp[i]}")

    # ---- per-frame invariants ---------------------------------------------
    for name in order:
        f = frames[name]
        c.ok(f[IDX["exec"]] == f[IDX["ok"]] + f[IDX["fail"]], f"{name} exec=ok+fail")
        c.ok(f[IDX["fail"]] == f[IDX["nofile"]] + f[IDX["bad_total"]],
             f"{name} fail=nofile+bad")
        bad_terms = sum(f[IDX[n]] for n in (
            "short_hdr", "bad_magic", "pt_fail", "ph_read", "memsz_lt",
            "overflow", "unaligned", "seg_alloc", "loadseg", "stack_alloc",
            "arg_space", "arg_copyout"))
        c.ok(f[IDX["bad_total"]] == bad_terms, f"{name} bad_total=sum(causes)")
        c.ok(f[IDX["bad_pt_free"]] ==
             f[IDX["bad_total"]] - f[IDX["short_hdr"]] - f[IDX["bad_magic"]]
             - f[IDX["pt_fail"]],
             f"{name} bad_pt_free = bad after proc_pagetable")
        c.ok(f[IDX["bad_kept_old"]] == f[IDX["bad_pt_free"]], f"{name} old pagetable intact")
        c.ok(f[IDX["ok"]] == f[IDX["commit_old_free"]], f"{name} ok=commit_old_free")
        c.ok(f[IDX["exec"]] - f[IDX["call"]] ==
             1 - f[IDX["path_fail"]] - f[IDX["arg_fail"]],
             f"{name} init kexec accounts for the +1")
        c.ok(f[IDX["cur_sz"]] == 24576, f"{name} cur_sz 6 pages")
        c.ok(f[IDX["path_fail"]] == 0, f"{name} path_fail 0")
        for z in ("pt_fail", "ph_read", "stack_alloc", "arg_copyout"):
            c.ok(f[IDX[z]] == 0, f"{name} {z} untriggered")
        if name in POST_BOUNDARY:
            c.ok(f[IDX["last_old_pages"]] == 6 and f[IDX["last_new_pages"]] == 4
                 and f[IDX["last_argc"]] == 2, f"{name} last_* after echo commit")
        else:
            c.ok(f[IDX["last_old_pages"]] == 21 and f[IDX["last_new_pages"]] == 6
                 and f[IDX["last_argc"]] == 1, f"{name} last_* still probe exec")

    # ---- scenario child / wait lines --------------------------------------
    idx = {ln: i for i, ln in enumerate(log)}
    for fname, tag in FAILING_CHILDREN.items():
        child = f"XO043_{tag}_CHILD ret=-1 before_sz=24576 after_sz=24576"
        c.ok(child in idx, child)
        wait = f"XO043_{tag}_WAIT pid={WAIT_PIDS[tag]} forkpid={WAIT_PIDS[tag]} status=0"
        c.ok(wait in idx, wait)
        c.ok(idx[child] < idx[wait] < frame_pos[fname], f"{tag} order")
    # F9: exec commits, the echo child dies at once; no CHILD line.
    c.ok(not any(x.startswith("XO043_F9_CHILD") for x in log), "F9 no child line")
    c.ok("XO043_F9_WAIT pid=13 forkpid=13 status=-1" in idx, "F9 wait status -1")
    # F12: exec succeeds, echo prints and exits 0.
    c.ok("XO043_OK" in idx, "F12 echo ran")
    c.ok("XO043_F12_WAIT pid=16 forkpid=16 status=0" in idx, "F12 wait status 0")
    c.ok(not any("XO043_F12_EXEC_RETURNED" in x for x in log), "F12 exec did not return")
    # Guard-page trap of the F9 child is visible in the raw serial log.
    raw = (d / "run1.log").read_text(errors="replace")
    c.ok("usertrap(): unexpected scause 0xf pid=13" in raw, "F9 guard fault pid")
    c.ok("sepc=0xa stval=0x2ff8" in raw, "F9 guard fault pc/addr")

    # ---- page accounting for the rollback shapes ---------------------------
    f8 = frames["f8_loadseg"]
    c.ok(f8[IDX["last_bad_sz"]] == 2345, "F8 sz = echo text memsz")
    c.ok(f8[IDX["last_bad_pages"]] == (2345 + 4095) // 4096, "F8 pages = PGROUNDUP")
    f7 = frames["f7_segalloc"]
    c.ok(f7[IDX["last_bad_sz"]] == 0 and f7[IDX["last_bad_pages"]] == 0,
         "F7 uvmalloc failed before sz advanced")
    f10 = frames["f10_argspace"]
    c.ok(f10[IDX["last_bad_sz"]] == 0x4000, "F10 sz = echo segments + 2 stack pages")
    c.ok(f10[IDX["last_bad_pages"]] == 4, "F10 pages = 4")
    f9 = frames["f9_boundary"]
    c.ok(f9[IDX["last_new_pages"]] == f10[IDX["last_bad_pages"]],
         "F9 committed pages = F10 freed pages")
    c.ok(frames["f12_ok"][IDX["last_new_pages"]] == 4, "F12 committed 4 pages")
    c.ok(f9[IDX["last_old_pages"]] == 6 and f9[IDX["cur_sz"]] == 24576,
         "F9 freed the child's 6 old pages")

    print(f"checks={c.checks} errors={c.errors}")
    return 0 if c.errors == 0 else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "results"))
