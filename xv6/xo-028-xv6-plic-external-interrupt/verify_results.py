#!/usr/bin/env python3
"""Offline checks for the XO028 PLIC external-interrupt experiment results."""

import re
import sys
from pathlib import Path

COMMIT = "fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
NAMES = ["prio_uart", "prio_virtio", "prio_unused", "senable", "threshold",
         "plic_claim", "plic_complete", "devintr_ext", "devintr_virtio",
         "devintr_uart", "virtio_intr"]
CNT_RE = re.compile(r"^XO028_CNT tag=(before|after) id=(\d+) name=(\w+) value=(\d+)$")
MMIO = {0: 1, 1: 1, 2: 0, 3: 1026, 4: 0}

checks = 0
failures = []


def check(cond, msg):
    global checks
    checks += 1
    if not cond:
        failures.append(msg)


def parse_tick(path):
    rows = {}
    order = []
    for line in path.read_text().splitlines():
        m = CNT_RE.match(line)
        check(m is not None, "%s: bad line %r" % (path.name, line))
        if not m:
            continue
        tag, idx, name, val = m.group(1), int(m.group(2)), m.group(3), int(m.group(4))
        check(0 <= idx < len(NAMES), "%s: id %d out of range" % (path.name, idx))
        check(idx < len(NAMES) and name == NAMES[idx], "%s: name/id mismatch %d/%s" % (path.name, idx, name))
        key = (tag, idx)
        check(key not in rows, "%s: duplicate %s" % (path.name, key))
        rows[key] = val
        order.append((tag, idx))
    check(len(order) == 22, "%s: expected 22 lines, got %d" % (path.name, len(order)))
    expected = [("before", i) for i in range(11)] + [("after", i) for i in range(11)]
    check(order == expected, "%s: snapshot order mismatch" % path.name)
    return rows


def main():
    res = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    check(res.is_dir(), "missing results dir %s" % res)

    env = (res / "environment.log").read_text()
    needles = [
        "XO028_ENV_BEGIN", "XO028_ENV_END", "source_commit=" + COMMIT,
        "image=geek-eda:xv6", "platform=linux/amd64",
        "image_id=sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c",
        "opt_xv6_git_diff_exit=0", "opt_xv6_status_empty=1",
    ]
    for needle in needles:
        check(needle in env, "environment.log missing %r" % needle)
    check("QEMU emulator version 8.2.2" in env, "qemu version 8.2.2")
    check("riscv64-unknown-elf-gcc (13.2.0" in env, "gcc version line")
    check("gdb-multiarch=GNU gdb (Ubuntu 15.1" in env, "gdb line")

    check((res / "commit.txt").read_text().strip() == COMMIT, "commit.txt mismatch")

    rc = dict(line.split("=", 1) for line in (res / "restore-check.txt").read_text().splitlines() if "=" in line)
    for key in ["opt_before_diff_exit", "opt_after_diff_exit", "src_before_diff_exit", "src_after_diff_exit"]:
        check(rc.get(key) == "0", "restore-check %s=%s" % (key, rc.get(key)))
    for key in ["opt_before_status_empty", "opt_after_status_empty", "src_before_status_empty", "src_after_status_empty"]:
        check(rc.get(key) == "1", "restore-check %s=%s" % (key, rc.get(key)))
    check((res / "upstream-before.diff").stat().st_size == 0, "upstream-before.diff not empty")
    check((res / "upstream-after.diff").stat().st_size == 0, "upstream-after.diff not empty")

    snap = (res / "source-snapshot.txt").read_text()
    for needle in ["patch_sha256=", "plicprobe_c_sha256=", "plic_claim_cnt", "plic_complete_cnt",
                   "devintr_ext_cnt", "devintr_virtio_cnt", "devintr_uart_cnt", "virtio_intr_cnt",
                   "sys_plicstat", "#define SYS_plicstat 25", "uint64 plicstat(int);",
                   "_plicprobe", 'entry("plicstat");', "PLIC_SCLAIM(hart)"]:
        check(needle in snap, "source-snapshot missing %r" % needle)
    check(re.search(r"patch_sha256=[0-9a-f]{64}", snap) is not None, "patch sha256 format")
    check(re.search(r"plicprobe_c_sha256=[0-9a-f]{64}", snap) is not None, "probe sha256 format")

    data = {}
    path = res / "plicstat.log"
    check(path.exists(), "missing plicstat.log")
    if path.exists():
        check(len(path.read_text().splitlines()) == 22, "plicstat.log line count")
        data = parse_tick(path)

    if data:
        def b(i): return data.get(("before", i), -1)
        def a(i): return data.get(("after", i), -1)
        for i, want in MMIO.items():
            check(b(i) == want, "before MMIO id=%d got %s want %d" % (i, b(i), want))
            check(a(i) == want, "after MMIO id=%d got %s want %d" % (i, a(i), want))
        for i in range(5, 11):
            check(a(i) >= b(i), "counter id=%d monotonic" % i)
        for tag, get in [("before", b), ("after", a)]:
            check(get(5) == get(6) == get(7), "%s: claim == complete == devintr_ext" % tag)
            check(get(8) == get(10), "%s: devintr_virtio == virtio_intr" % tag)
            check(get(7) == get(8) + get(9), "%s: ext == virtio + uart" % tag)
        dc = a(5) - b(5)
        dcomplete = a(6) - b(6)
        dext = a(7) - b(7)
        dv = a(8) - b(8)
        du = a(9) - b(9)
        dvi = a(10) - b(10)
        check(dc == dcomplete == dext, "delta claim/complete/ext differ: %d/%d/%d" % (dc, dcomplete, dext))
        check(dv == dvi, "delta virtio %d != virtio_intr %d" % (dv, dvi))
        check(dext == dv + du, "delta ext %d != virtio %d + uart %d" % (dext, dv, du))
        check(dv >= 10, "virtio delta %d below 10" % dv)
        check(du >= 200, "uart delta %d below 200" % du)
        check(dc >= 300, "claim delta %d below 300" % dc)

    log = (res / "run1.log").read_text()
    markers = ["$ plicprobe", "XO028_CNT tag=before", "XO028_RUN", "XO028_FILE n=27",
               "XO028_CNT tag=after", "XO028_DONE", "xo028-session-end"]
    pos = [log.find(m) for m in markers]
    check(all(p >= 0 for p in pos), "run1.log missing marker(s)")
    if all(p >= 0 for p in pos):
        check(pos == sorted(pos), "run1.log marker order")
    check("plicprobe" in log, "run1.log missing ls listing")
    check(log.count("XO028_CNT ") == 22, "run1.log XO028_CNT line count")

    if failures:
        for f in failures:
            print("FAIL: " + f)
        print("%d of %d checks FAILED" % (len(failures), checks))
        return 1
    print("ALL %d CHECKS PASSED" % checks)
    return 0


if __name__ == "__main__":
    sys.exit(main())
