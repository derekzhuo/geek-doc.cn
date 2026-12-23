#!/usr/bin/env python3
"""Print a compact per-SMP summary of the XO030 cost-probe logs.

Usage: python3 summarize.py results
Reads results/cost-probe-cp{1,2,4}.log and prints one line per phase so the
numbers fit a terminal card (< 100 columns).
"""

import re
import sys
from pathlib import Path

DEC = {"n", "bad", "ticks", "got", "pid"}


def parse_line(line):
    kv = {}
    for k, v in re.findall(r"(\w+)=([0-9A-Fa-fx]+)", line):
        kv[k] = int(v, 10) if k in DEC else int(v, 16)
    return kv


def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: python3 summarize.py <results-dir>")
    results = Path(sys.argv[1])
    for smp in (1, 2, 4):
        log = results / f"cost-probe-cp{smp}.log"
        if not log.exists():
            raise SystemExit(f"missing {log}")
        rows = {}
        for line in log.read_text(encoding="utf-8").splitlines():
            if line.startswith("XO030_"):
                rows[line.split()[0]] = line
        base = parse_line(rows["XO030_BASE"])
        ecall = parse_line(rows["XO030_ECALL"])
        timer = parse_line(rows["XO030_TIMER"])
        dev = parse_line(rows["XO030_DEV"])
        n = base["n"]
        print(
            f"cp{smp} BASE  n={n} avg={base['sum'] / n:.1f} "
            f"min={base['min']} max={base['max']}"
        )
        kc = ecall["k_count"]
        ua = ecall["user_sum"] / n
        ka = ecall["k_sum"] / kc
        print(
            f"cp{smp} ECALL user_avg={ua:.1f} k_avg={ka:.1f} "
            f"diff={ua - ka:.1f} k_count={kc} bad={ecall['bad']}"
        )
        ut = timer["ut_count"]
        kt = timer["kt_count"]
        ck = timer["clock_count"]
        print(
            f"cp{smp} TIMER ticks={timer['ticks']} "
            f"ut={ut}/{timer['ut_sum'] / ut:.1f} "
            f"kt={kt}/{(timer['kt_sum'] / kt if kt else 0):.1f} "
            f"clock={ck}/{timer['clock_sum'] / ck:.1f}"
        )
        dut = dev["ut_count"]
        dkt = dev["kt_count"]
        uart = dev["uart_count"]
        print(
            f"cp{smp} DEV   got={dev['got']} "
            f"ut={dut}/{dev['ut_sum'] / dut:.1f} "
            f"kt={dkt}/{(dev['kt_sum'] / dkt if dkt else 0):.1f} "
            f"uart={uart}/{dev['uart_sum'] / uart:.1f} "
            f"virtio={dev['virtio_count']} extra={dut + dkt - uart}"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
