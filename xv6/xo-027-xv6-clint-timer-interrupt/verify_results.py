#!/usr/bin/env python3
"""Offline checks for the XO027 timer-interrupt experiment results."""

import re
import sys
from pathlib import Path

COMMIT = "fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
NAMES = ["clockintr", "devintr_timer", "ut_timer", "kt_timer", "yield", "ticks"]
IVS = ["100000", "1000000", "5000000"]
PAUSE = {"100000": 200, "1000000": 20, "5000000": 4}
CNT_RE = re.compile(r"^XO027_CNT tag=(before|after) id=(\d+) name=(\w+) value=(\d+)$")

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
    check(len(order) == 12, "%s: expected 12 lines, got %d" % (path.name, len(order)))
    expected = [("before", i) for i in range(6)] + [("after", i) for i in range(6)]
    check(order == expected, "%s: snapshot order mismatch" % path.name)
    return rows


def main():
    res = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    check(res.is_dir(), "missing results dir %s" % res)

    env = (res / "environment.log").read_text()
    needles = [
        "XO027_ENV_BEGIN", "XO027_ENV_END", "source_commit=" + COMMIT,
        "image=geek-eda:xv6", "platform=linux/amd64",
        "image_id=sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c",
        "tick_intervals=100000,1000000,5000000",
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
    for needle in ["patch_sha256=", "timerprobe_c_sha256=", "ut_timer_cnt", "kt_timer_cnt",
                   "devintr_timer_cnt", "clockintr_cnt++", "sys_tickcnt",
                   "#define SYS_tickcnt 24", "uint64 tickcnt(int);",
                   "_timerprobe", 'entry("tickcnt");', "yield_cnt++"]:
        check(needle in snap, "source-snapshot missing %r" % needle)
    check(re.search(r"patch_sha256=[0-9a-f]{64}", snap) is not None, "patch sha256 format")
    check(re.search(r"timerprobe_c_sha256=[0-9a-f]{64}", snap) is not None, "probe sha256 format")

    ivlines = [l.strip() for l in (res / "intervals.log").read_text().splitlines() if l.strip()]
    check(len(ivlines) == 3, "intervals.log line count")
    intervals = {}
    for line in ivlines:
        kv = dict(x.split("=", 1) for x in line.split())
        iv = kv.get("interval", "")
        if iv not in PAUSE:
            check(False, "unexpected interval %r" % iv)
            continue
        check(kv.get("pause_ticks") == str(PAUSE[iv]), "pause_ticks mismatch %s" % iv)
        check(kv.get("timer_line") == "w_stimecmp(r_time()+%s)" % iv, "timer_line mismatch %s" % iv)
        check(re.fullmatch(r"[0-9a-f]{64}", kv.get("kernel_sha256", "")) is not None, "kernel hash format %s" % iv)
        intervals[iv] = kv
    check(sorted(intervals) == sorted(IVS), "three intervals present")
    check(len(set(v.get("kernel_sha256") for v in intervals.values())) == 3, "three kernels should differ")

    data = {}
    for iv in IVS:
        path = res / ("tickcnt-%s.log" % iv)
        check(path.exists(), "missing %s" % path.name)
        if path.exists():
            data[iv] = parse_tick(path)

    check(len(data) == 3, "three tickcnt logs")
    if len(data) == 3:
        deltas = {}
        for iv in IVS:
            d = data[iv]
            b = [d[("before", i)] for i in range(6)]
            a = [d[("after", i)] for i in range(6)]
            check(a[0] >= b[0], "%s: clockintr monotonic" % iv)
            check(a[5] == a[0], "%s: ticks == clockintr (after)" % iv)
            check(b[5] == b[0], "%s: ticks == clockintr (before)" % iv)
            check(a[1] == a[0], "%s: devintr_timer == clockintr (after)" % iv)
            check(b[1] == b[0], "%s: devintr_timer == clockintr (before)" % iv)
            check(a[4] == a[2] + a[3], "%s: yield == ut_timer + kt_timer (after)" % iv)
            check(b[4] == b[2] + b[3], "%s: yield == ut_timer + kt_timer (before)" % iv)
            dclk = a[0] - b[0]
            dut = a[2] - b[2]
            dkt = a[3] - b[3]
            dy = a[4] - b[4]
            check(dut >= PAUSE[iv], "%s: ut_timer delta %d below pause ticks %d" % (iv, dut, PAUSE[iv]))
            check(dy == dut + dkt, "%s: yield delta %d != ut %d + kt %d" % (iv, dy, dut, dkt))
            check(dclk == dy + 2, "%s: clockintr delta %d != yield %d + 2" % (iv, dclk, dy))
            check(dkt <= 10, "%s: kt_timer delta %d too high" % (iv, dkt))
            deltas[iv] = (dclk, dut, dkt, dy)
        y1 = deltas["100000"][3] / deltas["1000000"][3]
        y2 = deltas["1000000"][3] / deltas["5000000"][3]
        c1 = deltas["100000"][0] / deltas["1000000"][0]
        c2 = deltas["1000000"][0] / deltas["5000000"][0]
        check(7.0 <= y1 <= 13.0, "yield ratio 10ms/100ms %.2f" % y1)
        check(2.5 <= y2 <= 6.0, "yield ratio 100ms/500ms %.2f" % y2)
        check(7.0 <= c1 <= 13.0, "clockintr ratio 10ms/100ms %.2f" % c1)
        check(2.5 <= c2 <= 6.0, "clockintr ratio 100ms/500ms %.2f" % c2)
        check(deltas["100000"][3] > deltas["1000000"][3] > deltas["5000000"][3], "yield deltas strictly decreasing")

    for iv in IVS:
        log = (res / ("run-%s.log" % iv)).read_text()
        cmd = "$ timerprobe %d" % PAUSE[iv]
        markers = [cmd, "XO027_CNT tag=before", "XO027_RUN pause_ticks=%d" % PAUSE[iv],
                   "XO027_CNT tag=after", "XO027_DONE", "xo027-session-end"]
        pos = [log.find(m) for m in markers]
        check(all(p >= 0 for p in pos), "run-%s.log missing marker(s)" % iv)
        if all(p >= 0 for p in pos):
            check(pos == sorted(pos), "run-%s.log marker order" % iv)
        check("timerprobe" in log, "run-%s.log missing ls listing" % iv)

    if failures:
        for f in failures:
            print("FAIL: " + f)
        print("%d of %d checks FAILED" % (len(failures), checks))
        return 1
    print("ALL %d CHECKS PASSED" % checks)
    return 0


if __name__ == "__main__":
    sys.exit(main())
