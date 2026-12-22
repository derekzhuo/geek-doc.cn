#!/usr/bin/env python3
"""Offline verifier for the XO026 UART/console interrupt-chain experiment."""

import re
import sys
from pathlib import Path

EXPECTED_COMMIT = "fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
EXPECTED_IMAGE_ID = (
    "sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c"
)

NAMES = [
    "plic_claim",
    "plic_complete",
    "devintr_uart",
    "uartintr",
    "uartintr_txwake",
    "uartintr_rx",
    "consoleintr",
    "console_stored",
    "console_wakeup",
    "consoleread_sleep",
    "consoleread_wake",
    "consoleread_ret",
]

TAGS = ["before", "wait", "after"]

passed = 0
failed = 0


def check(cond, label, detail=""):
    global passed, failed
    if cond:
        passed += 1
        print(f"PASS  {label}")
    else:
        failed += 1
        print(f"FAIL  {label} {detail}")


def parse_counts(lines):
    data = {}
    for line in lines:
        m = re.match(
            r"^XO026_CNT tag=(\S+) id=(\d+) name=(\S+) value=(\d+)$", line
        )
        if not m:
            continue
        tag, cid, name, value = m.group(1), int(m.group(2)), m.group(3), int(m.group(4))
        data.setdefault(tag, []).append((cid, name, value))
    return data


def main():
    if len(sys.argv) != 2:
        print("usage: python3 verify_results.py results", file=sys.stderr)
        return 2
    results = Path(sys.argv[1])
    run1 = results / "run1.log"
    cntlog = results / "uartcnt.log"
    envlog = results / "environment.log"
    restore = results / "restore-check.txt"
    commit = results / "commit.txt"
    snapshot = results / "source-snapshot.txt"
    before_diff = results / "upstream-before.diff"
    after_diff = results / "upstream-after.diff"

    for p in (run1, cntlog, envlog, restore, commit, snapshot, before_diff, after_diff):
        check(p.exists(), f"file exists: {p.name}")
    if failed:
        print(f"\n{passed} passed, {failed} failed")
        return 1

    run1_text = run1.read_text(errors="replace")
    run1_lines = run1_text.splitlines()
    cnt_lines = cntlog.read_text().splitlines()
    env_text = envlog.read_text(errors="replace")
    snapshot_text = snapshot.read_text(errors="replace")
    commit_text = commit.read_text().strip()
    restore_text = restore.read_text(errors="replace")

    check(commit_text == EXPECTED_COMMIT, "commit.txt equals fixed upstream commit")
    check(f"source_commit={EXPECTED_COMMIT}" in env_text, "environment records fixed source commit")
    check(f"image_id={EXPECTED_IMAGE_ID}" in env_text, "environment records geek-eda:xv6 image id")
    check("qemu_machine=virt memory_mib=128 smp=1 display=none serial=pipe monitor=none" in env_text,
          "environment records QEMU virt 128M smp=1 pipe serial")
    check("gcc-riscv64-unknown-elf=" in env_text and "13.2.0" in env_text, "environment records gcc 13.2.0")
    check("QEMU emulator version 8.2.2" in env_text, "environment records QEMU 8.2.2")
    check("python=Python 3.12.3" in env_text, "environment records container Python 3.12.3")

    for key, val in [
        ("opt_before_diff_exit", "0"),
        ("opt_before_status_empty", "1"),
        ("opt_after_diff_exit", "0"),
        ("opt_after_status_empty", "1"),
        ("src_before_diff_exit", "0"),
        ("src_before_status_empty", "1"),
        ("src_after_diff_exit", "0"),
        ("src_after_status_empty", "1"),
    ]:
        check(f"{key}={val}" in restore_text, f"restore-check records {key}={val}")
    check(before_diff.stat().st_size == 0, "upstream-before.diff is empty")
    check(after_diff.stat().st_size == 0, "upstream-after.diff is empty")

    check("11 files changed" in snapshot_text, "source-snapshot diff stat covers 11 files")
    for needle in [
        "kernel/plic.c",
        "uartintr(void)",
        "consoleintr(",
        "consoleread(",
        "devintr_uart_cnt",
        "sys_uartcnt(void)",
        "SYS_uartcnt",
        "_uartprobe",
        "uartcnt",
    ]:
        check(needle in snapshot_text, f"source-snapshot includes {needle}")

    check(len(cnt_lines) == 36, "uartcnt.log has 36 XO026_CNT lines", f"got {len(cnt_lines)}")
    check(all(line.startswith("XO026_CNT ") for line in cnt_lines),
          "uartcnt.log only contains XO026_CNT lines")
    run_cnt_lines = [line for line in run1_lines if line.startswith("XO026_CNT ")]
    check(run_cnt_lines == cnt_lines, "run1.log XO026_CNT lines match uartcnt.log exactly")

    parsed = parse_counts(cnt_lines)
    check(sorted(parsed.keys()) == sorted(TAGS), "three snapshot tags before/wait/after present")
    for tag in TAGS:
        entries = parsed.get(tag, [])
        check(len(entries) == 12, f"{tag} has 12 counters", f"got {len(entries)}")
        check([e[0] for e in entries] == list(range(12)), f"{tag} ids are 0..11 in order")
        check([e[1] for e in entries] == NAMES, f"{tag} counter names match schema")
    vals = {tag: {name: v for _, name, v in parsed[tag]} for tag in TAGS}

    for tag in TAGS:
        v = vals[tag]
        check(v["plic_claim"] == v["plic_complete"], f"{tag}: plic_claim == plic_complete")
        check(v["devintr_uart"] == v["uartintr"], f"{tag}: devintr_uart == uartintr")
        check(v["uartintr_rx"] == v["consoleintr"] == v["console_stored"],
              f"{tag}: uartintr_rx == consoleintr == console_stored")
        check(v["console_wakeup"] == v["consoleread_wake"],
              f"{tag}: console_wakeup == consoleread_wake")
        check(v["uartintr_txwake"] <= v["uartintr"],
              f"{tag}: uartintr_txwake <= uartintr")

    for name in NAMES:
        seq = [vals[tag][name] for tag in TAGS]
        check(seq[0] <= seq[1] <= seq[2], f"monotonic: {name}", f"{seq}")

    b, w, a = vals["before"], vals["wait"], vals["after"]

    check(w["consoleread_sleep"] - b["consoleread_sleep"] == 1,
          "before->wait: consoleread_sleep +1 (child blocked in read)")
    check(w["consoleread_wake"] == b["consoleread_wake"],
          "before->wait: consoleread_wake unchanged (child still asleep)")
    check(w["consoleread_ret"] == b["consoleread_ret"],
          "before->wait: consoleread_ret unchanged (read has not returned)")
    check(w["uartintr_rx"] == b["uartintr_rx"],
          "before->wait: uartintr_rx unchanged (no keyboard input yet)")
    check(w["consoleintr"] == b["consoleintr"], "before->wait: consoleintr unchanged")
    check(w["console_stored"] == b["console_stored"], "before->wait: console_stored unchanged")
    check(w["console_wakeup"] == b["console_wakeup"], "before->wait: console_wakeup unchanged")

    tx_delta = w["uartintr"] - b["uartintr"]
    check(tx_delta > 0, "before->wait: uartintr increases from output TX interrupts", f"delta={tx_delta}")
    check(w["uartintr_txwake"] - b["uartintr_txwake"] == tx_delta,
          "before->wait: uartintr_txwake delta equals uartintr delta")
    check(w["devintr_uart"] - b["devintr_uart"] == tx_delta,
          "before->wait: devintr_uart delta equals uartintr delta")
    check(w["plic_claim"] - b["plic_claim"] == tx_delta,
          "before->wait: plic_claim delta equals uartintr delta")
    check(w["plic_complete"] - b["plic_complete"] == tx_delta,
          "before->wait: plic_complete delta equals uartintr delta")

    check(a["uartintr_rx"] - w["uartintr_rx"] == 4,
          "wait->after: uartintr_rx +4 (a, b, c, newline)")
    check(a["consoleintr"] - w["consoleintr"] == 4, "wait->after: consoleintr +4")
    check(a["console_stored"] - w["console_stored"] == 4, "wait->after: console_stored +4")
    check(a["console_wakeup"] - w["console_wakeup"] == 1,
          "wait->after: console_wakeup +1 (only newline wakes)")
    check(a["consoleread_sleep"] == w["consoleread_sleep"],
          "wait->after: consoleread_sleep unchanged (child already asleep)")
    check(a["consoleread_wake"] - w["consoleread_wake"] == 1,
          "wait->after: consoleread_wake +1 (child resumes after sleep)")
    check(a["consoleread_ret"] - w["consoleread_ret"] == 1,
          "wait->after: consoleread_ret +1 (line returned)")

    def index_of(pattern):
        for i, line in enumerate(run1_lines):
            if line == pattern:
                return i
        return -1

    i_wait_marker = index_of("XO026_WAIT")
    i_before = index_of(f"XO026_CNT tag=before id=0 name=plic_claim value={b['plic_claim']}")
    i_wait_cnt = index_of(f"XO026_CNT tag=wait id=0 name=plic_claim value={w['plic_claim']}")
    i_after = index_of(f"XO026_CNT tag=after id=0 name=plic_claim value={a['plic_claim']}")
    i_read = [i for i, line in enumerate(run1_lines) if line.startswith("XO026_READ ")]
    i_done = index_of("XO026_DONE")
    anchors_ok = all(x >= 0 for x in [i_before, i_wait_marker, i_wait_cnt, i_after, i_done])
    check(anchors_ok and len(i_read) == 1,
          "run1.log contains before/WAIT/wait/READ/after/DONE anchors")
    check(i_before < i_wait_marker < i_wait_cnt < i_read[0] < i_after < i_done,
          "run1.log anchor order: before < WAIT < wait < READ < after < DONE")
    check(run1_lines[i_read[0]] == "XO026_READ n=4 hex=6162630a",
          "run1.log READ line records n=4 hex=6162630a")
    check("abc" in run1_lines[i_wait_cnt:i_read[0]],
          "echoed input 'abc' appears between wait snapshot and READ line")
    check("XO026_PROBE pid=" in run1_text, "run1.log records probe pid")
    check("panic" not in run1_text.lower(), "run1.log has no panic")
    check("unexpected interrupt" not in run1_text, "run1.log has no unexpected interrupt")
    check("xo026-session-end" in run1_text, "run1.log ends with session-end echo")

    print(f"PASS {passed} / FAIL {failed}")
    if failed:
        return 1
    print(f"ALL {passed} CHECKS PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
