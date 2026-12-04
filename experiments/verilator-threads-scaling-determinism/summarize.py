#!/usr/bin/env python3
import glob
import re
import statistics
import sys

cycles = int(sys.argv[1])
rows = {}
rounds = {}
for f in sorted(glob.glob("results/run-t*.log")):
    n = int(re.search(r"run-t(\d+)", f).group(1))
    elapsed, user, sysc, rss = [], [], [], []
    for line in open(f):
        m = re.search(r"Elapsed .*: ([\d:.]+)", line)
        if m:
            v = m.group(1).split(":")
            elapsed.append(float(v[0]) * 60 + float(v[1]) if len(v) == 2 else float(v[0]))
        m = re.search(r"User time .*: ([\d.]+)", line)
        if m:
            user.append(float(m.group(1)))
        m = re.search(r"System time .*: ([\d.]+)", line)
        if m:
            sysc.append(float(m.group(1)))
        m = re.search(r"Maximum resident .*: (\d+)", line)
        if m:
            rss.append(int(m.group(1)))
    rows[n] = (statistics.median(elapsed), statistics.median(user),
               statistics.median(sysc), statistics.median(rss))
    rounds[n] = elapsed

base = rows[1][0]
print("per-round wall clock (seconds), 5 rounds each:")
for n in sorted(rows):
    detail = " ".join(f"{v:.3f}" for v in rounds[n])
    print(f"threads={n:>2} rounds=[{detail}]")
print("")
print("median of 5 rounds:")
for n in sorted(rows):
    em, um, sm, rm = rows[n]
    print(f"threads={n:>2} wall_median={em:.3f}s speedup={base/em:.2f}x "
          f"user_median={um:.3f}s sys_median={sm:.3f}s rss_median={rm:.0f}KB "
          f"throughput={cycles/em:,.0f} cycles/s")
