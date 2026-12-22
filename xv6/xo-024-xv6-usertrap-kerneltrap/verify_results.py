#!/usr/bin/env python3
"""Offline verification for the xo-024 usertrap/kerneltrap counter log."""

import re
import sys
from pathlib import Path

EXPECTED_COMMIT = "fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
EXPECTED_IMAGE_ID = "sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c"
NAMES = [
    "ut_ecall",
    "ut_ecall_killed",
    "ut_dev1",
    "ut_dev2",
    "ut_vmfault",
    "ut_unexpected",
    "ut_kill",
    "kt_dev1",
    "kt_dev2",
    "kt_yield",
    "kt_timer_noproc",
    "kt_unknown",
    "dev_uart_irq",
    "dev_virtio_irq",
    "dev_other_irq",
    "reserved",
]
CNT_RE = re.compile(r"^XO024_CNT tag=(\w+) id=(\d+) name=(\w+) value=(\d+)$")
TAGS = ["pre", "postspin", "post"]

checks = []


def check(name, cond, detail=""):
    checks.append((name, bool(cond), detail))


def main():
    results = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("results")
    run1_path = results / "run1.log"
    check("results/run1.log exists", run1_path.is_file(), str(run1_path))
    if not run1_path.is_file():
        report()
        return 1

    text = run1_path.read_text(encoding="utf-8", errors="replace").replace("\r\n", "\n")
    lines = text.splitlines()
    cnt_lines = [l for l in lines if l.startswith("XO024_CNT")]
    parsed = []
    malformed = []
    for line in cnt_lines:
        m = CNT_RE.match(line)
        if not m:
            malformed.append(line)
        else:
            parsed.append((m.group(1), int(m.group(2)), m.group(3), int(m.group(4))))

    check("run1.log has 48 XO024_CNT lines", len(cnt_lines) == 48, f"count={len(cnt_lines)}")
    check("all XO024_CNT lines are well formed", not malformed, f"malformed={malformed[:3]}")
    check("no truncated XO024_CNT fragments", text.count("XO024_CNT") == len(cnt_lines),
          f"raw={text.count('XO024_CNT')} lines={len(cnt_lines)}")

    bad_markers = []
    for line in lines:
        if line.startswith("XO024_") and not (
            CNT_RE.match(line)
            or re.match(r"^XO024_TRAPSTATS pid=\d+$", line)
            or line in ("XO024_SPIN_BEGIN", "XO024_SPIN_END", "XO024_DONE")
            or re.match(r"^XO024_LAZY addr=0x[0-9a-f]+ ok=1$", line)
        ):
            bad_markers.append(line)
    check("all XO024_ marker lines intact", not bad_markers, f"bad={bad_markers[:3]}")
    check("TRAPSTATS marker present", re.search(r"^XO024_TRAPSTATS pid=\d+$", text, re.M) is not None)
    check("SPIN_BEGIN/SPIN_END/DONE markers present",
          "XO024_SPIN_BEGIN" in text and "XO024_SPIN_END" in text and "XO024_DONE" in text)
    check("lazy fault line ok=1", text.count("XO024_LAZY addr=0x4000 ok=1") == 1,
          str(re.findall(r"XO024_LAZY .*", text)))

    # Ordering: pre snapshot -> spin -> postspin -> lazy write -> post snapshot -> done
    i_pre = text.find("tag=pre id=0")
    i_spin_b = text.find("XO024_SPIN_BEGIN")
    i_spin_e = text.find("XO024_SPIN_END")
    i_postspin = text.find("tag=postspin id=0")
    i_lazy = text.find("XO024_LAZY addr=0x4000 ok=1")
    i_post = text.find("tag=post id=0")
    i_done = text.find("XO024_DONE")
    check("log ordering pre<spin<postspin<lazy<post<done",
          all(i >= 0 for i in (i_pre, i_spin_b, i_spin_e, i_postspin, i_lazy, i_post, i_done))
          and i_pre < i_spin_b < i_spin_e < i_postspin < i_lazy < i_post < i_done,
          f"idx={i_pre},{i_spin_b},{i_spin_e},{i_postspin},{i_lazy},{i_post},{i_done}")

    # Shell interaction traces in serial output
    check("shell ran ls", "$ ls" in text and "README" in text and "trapstats" in text)
    check("shell ran cat README", "$ cat README" in text and "xv6 is a re-implementation" in text)
    check("shell ran trapstats", "$ trapstats" in text and "XO024_TRAPSTATS pid=" in text)
    check("session end marker echoed", "xo024-session-end" in text)

    # Reconstruct count tables from the printed lines
    counts = {tag: {} for tag in TAGS}
    seq_tags = []
    for tag, idx, name, value in parsed:
        seq_tags.append((tag, idx, name))
        counts[tag][idx] = value
    expected_seq = [(tag, idx, NAMES[idx]) for tag in TAGS for idx in range(16)]
    check("counters printed in tag order with ids 0..15 and expected names",
          seq_tags == expected_seq,
          f"got_first={seq_tags[:2]} got_last={seq_tags[-2:]}")

    if len(parsed) == 48 and seq_tags == expected_seq:
        def v(tag, name):
            return counts[tag][NAMES.index(name)]

        # Non-zero coverage for the four trap classes and both trap entry points
        check("ut_ecall non-zero in every snapshot",
              all(v(t, "ut_ecall") > 0 for t in TAGS),
              str([v(t, "ut_ecall") for t in TAGS]))
        check("ut_ecall grows pre -> post (shell + program syscalls)",
              v("pre", "ut_ecall") < v("postspin", "ut_ecall") < v("post", "ut_ecall"),
              f"{v('pre','ut_ecall')} -> {v('postspin','ut_ecall')} -> {v('post','ut_ecall')}")
        check("ut_dev1 was zero before spin and becomes non-zero after spin",
              v("pre", "ut_dev1") == 0 and v("postspin", "ut_dev1") >= 5,
              f"{v('pre','ut_dev1')} -> {v('postspin','ut_dev1')}")
        check("ut_dev1 holds through post snapshot",
              v("post", "ut_dev1") >= v("postspin", "ut_dev1") > 0,
              f"{v('postspin','ut_dev1')} -> {v('post','ut_dev1')}")
        check("ut_dev2 was zero before spin and becomes non-zero after U-mode spin",
              v("pre", "ut_dev2") == 0 and v("postspin", "ut_dev2") > 0,
              f"{v('pre','ut_dev2')} -> {v('postspin','ut_dev2')}")
        check("ut_dev2 holds through post snapshot",
              v("post", "ut_dev2") >= v("postspin", "ut_dev2") > 0,
              f"{v('postspin','ut_dev2')} -> {v('post','ut_dev2')}")
        check("ut_vmfault stays 0 until the lazy sbrk store",
              v("pre", "ut_vmfault") == 0 and v("postspin", "ut_vmfault") == 0,
              f"pre={v('pre','ut_vmfault')} postspin={v('postspin','ut_vmfault')}")
        check("ut_vmfault becomes exactly 1 after the lazy store",
              v("post", "ut_vmfault") == 1,
              f"post={v('post','ut_vmfault')}")
        check("ut_unexpected and ut_kill stay zero",
              all(v(t, "ut_unexpected") == 0 and v(t, "ut_kill") == 0 for t in TAGS),
              str([(v(t, "ut_unexpected"), v(t, "ut_kill")) for t in TAGS]))
        check("ut_ecall_killed stays zero",
              all(v(t, "ut_ecall_killed") == 0 for t in TAGS))

        # kerneltrap branches
        check("kt_dev1 non-zero in every snapshot",
              all(v(t, "kt_dev1") > 0 for t in TAGS),
              str([v(t, "kt_dev1") for t in TAGS]))
        check("kt_dev1 grows across snapshots",
              v("pre", "kt_dev1") < v("postspin", "kt_dev1") < v("post", "kt_dev1"))
        check("kt_dev2 non-zero in every snapshot",
              all(v(t, "kt_dev2") > 0 for t in TAGS),
              str([v(t, "kt_dev2") for t in TAGS]))
        check("kt_dev2 grows across snapshots",
              v("pre", "kt_dev2") <= v("postspin", "kt_dev2") <= v("post", "kt_dev2")
              and v("post", "kt_dev2") > v("pre", "kt_dev2"))
        check("kt_yield non-zero (timer in kernel with myproc()!=0)",
              all(v(t, "kt_yield") > 0 for t in TAGS),
              str([v(t, "kt_yield") for t in TAGS]))
        check("kt_unknown stays zero in all snapshots",
              all(v(t, "kt_unknown") == 0 for t in TAGS))

        # PLIC source counters
        check("device UART IRQ counter non-zero",
              all(v(t, "dev_uart_irq") > 0 for t in TAGS),
              str([v(t, "dev_uart_irq") for t in TAGS]))
        check("device VIRTIO IRQ counter non-zero",
              all(v(t, "dev_virtio_irq") > 0 for t in TAGS),
              str([v(t, "dev_virtio_irq") for t in TAGS]))
        check("other PLIC IRQ counter stays zero",
              all(v(t, "dev_other_irq") == 0 for t in TAGS))
        check("reserved counter stays zero",
              all(v(t, "reserved") == 0 for t in TAGS))

        # Independent cross-counter reconstruction (sequential reads in one snapshot
        # drift slightly while lines are printed, so allow a small bound).
        for t in TAGS:
            total_dev1 = v(t, "ut_dev1") + v(t, "kt_dev1")
            plic_sum = v(t, "dev_uart_irq") + v(t, "dev_virtio_irq") + v(t, "dev_other_irq")
            diff = plic_sum - total_dev1
            check(f"{t}: PLIC source sum covers devintr==1 total within drift",
                  0 <= diff <= 1000,
                  f"plic={plic_sum} dev1={total_dev1} diff={diff}")
            timer_split = v(t, "kt_yield") + v(t, "kt_timer_noproc")
            check(f"{t}: kt_dev2 equals kt_yield + kt_timer_noproc (drift <=1)",
                  abs(v(t, "kt_dev2") - timer_split) <= 1,
                  f"kt_dev2={v(t,'kt_dev2')} yield={v(t,'kt_yield')} noproc={v(t,'kt_timer_noproc')}")
            check(f"{t}: kt_yield <= kt_dev2",
                  v(t, "kt_yield") <= v(t, "kt_dev2"))

        # Monotonic per counter (reads are sequential; counters never decrease)
        check("all counters are monotonic pre <= postspin <= post",
              all(v("pre", n) <= v("postspin", n) <= v("post", n) for n in NAMES),
              "monotonic")

        # Printed trapcnt.log matches the run1.log extraction exactly
        trapcnt_path = results / "trapcnt.log"
        check("results/trapcnt.log exists", trapcnt_path.is_file())
        if trapcnt_path.is_file():
            expected = "\n".join(cnt_lines) + "\n"
            check("trapcnt.log equals XO024_CNT lines in run1.log",
                  trapcnt_path.read_text(encoding="utf-8") == expected)

    # Source restoration and pristine upstream evidence
    for fname in ("upstream-before.diff", "upstream-after.diff"):
        p = results / fname
        check(f"results/{fname} exists", p.is_file())
        if p.is_file():
            check(f"results/{fname} is 0 bytes", p.stat().st_size == 0, f"size={p.stat().st_size}")

    restore_path = results / "restore-check.txt"
    check("results/restore-check.txt exists", restore_path.is_file())
    if restore_path.is_file():
        kv = {}
        for line in restore_path.read_text().splitlines():
            if "=" in line:
                k, val = line.split("=", 1)
                kv[k.strip()] = val.strip()
        for key in (
            "opt_before_diff_exit", "opt_after_diff_exit",
            "src_before_diff_exit", "src_after_diff_exit",
        ):
            check(f"restore {key}=0", kv.get(key) == "0", kv.get(key, "missing"))
        for key in (
            "opt_before_status_empty", "opt_after_status_empty",
            "src_before_status_empty", "src_after_status_empty",
        ):
            check(f"restore {key}=1", kv.get(key) == "1", kv.get(key, "missing"))
        check("restore commit matches", kv.get("commit") == EXPECTED_COMMIT, kv.get("commit", "missing"))

    commit_path = results / "commit.txt"
    check("results/commit.txt exists", commit_path.is_file())
    if commit_path.is_file():
        check("commit.txt matches pinned xv6 commit",
              commit_path.read_text().strip() == EXPECTED_COMMIT, commit_path.read_text().strip())

    snap_path = results / "source-snapshot.txt"
    check("results/source-snapshot.txt exists", snap_path.is_file())
    if snap_path.is_file():
        snap = snap_path.read_text(encoding="utf-8", errors="replace")
        required = [
            "trapcnt[TRAPCNT_UT_ECALL]++;",
            "trapcnt[TRAPCNT_UT_DEV1]++;",
            "trapcnt[TRAPCNT_UT_DEV2]++;",
            "trapcnt[TRAPCNT_UT_VMFAULT]++;",
            "trapcnt[TRAPCNT_UT_UNEXPECTED]++;",
            "trapcnt[TRAPCNT_UT_KILL]++;",
            "trapcnt[TRAPCNT_KT_DEV1]++;",
            "trapcnt[TRAPCNT_KT_DEV2]++;",
            "trapcnt[TRAPCNT_KT_YIELD]++;",
            "trapcnt[TRAPCNT_KT_TIMER_NOPROC]++;",
            "trapcnt[TRAPCNT_KT_UNKNOWN]++;",
            "trapcnt[TRAPCNT_DEV_UART_IRQ]++;",
            "trapcnt[TRAPCNT_DEV_VIRTIO_IRQ]++;",
            "sys_trapcnt",
            "[SYS_trapcnt] = sys_trapcnt",
            "entry(\"trapcnt\")",
            "_trapstats",
            "uint64 trapcnt(int);",
            "if (r_scause() == 8)",
            "intr_on();",
            "syscall();",
            "prepare_return();",
            "if (which_dev == 2 && myproc() != 0)",
            "w_sepc(sepc);",
            "w_sstatus(sstatus);",
        ]
        missing = [s for s in required if s not in snap]
        check("source-snapshot.txt captures usertrap/kerneltrap/syscall instrumentation",
              not missing, f"missing={missing[:5]}")

    env_path = results / "environment.log"
    check("results/environment.log exists", env_path.is_file())
    if env_path.is_file():
        env = env_path.read_text(encoding="utf-8", errors="replace")
        required_env = [
            "host_uname=Darwin",
            "docker=client=",
            "image=geek-eda:xv6",
            "image_id=" + EXPECTED_IMAGE_ID,
            "source_commit=" + EXPECTED_COMMIT,
            "commands=./run.sh; python3 verify_results.py results",
            "QEMU emulator version 8.2.2",
            "riscv64-unknown-elf-gcc",
            "GNU gdb (Ubuntu 15.1",
            "container_uname=Linux",
            "opt_xv6_git_diff_exit=0",
            "opt_xv6_status_empty=1",
        ]
        missing_env = [s for s in required_env if s not in env]
        check("environment.log records host/toolchain/image/commands",
              not missing_env, f"missing={missing_env[:5]}")

    return report()


def report():
    failed = [c for c in checks if not c[1]]
    for name, ok, detail in checks:
        mark = "PASS" if ok else "FAIL"
        if not ok or detail:
            print(f"[{mark}] {name}" + (f" ({detail})" if detail and not ok else ""))
    if failed:
        print(f"FAILED {len(failed)}/{len(checks)} CHECKS")
        return 1
    print(f"ALL {len(checks)} CHECKS PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
