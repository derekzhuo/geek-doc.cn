#!/usr/bin/env python3
"""读取 measurements.csv，输出各形态墙钟/User/RSS 中位数与相对基线开销。"""
import csv
import statistics
import sys


def main(path: str) -> int:
    rows = {}
    with open(path, newline="") as fh:
        for row in csv.DictReader(fh):
            rows.setdefault(row["form"], []).append(row)
    med = {}
    print(f"{'form':<6}{'wall_med_s':>12}{'user_med_s':>12}{'rss_med_kb':>12}")
    for form in ("base", "line", "full"):
        data = rows[form]
        wall = statistics.median(float(r["wall_s"]) for r in data)
        user = statistics.median(float(r["user_s"]) for r in data)
        rss = statistics.median(int(r["maxrss_kb"]) for r in data)
        med[form] = (wall, user, rss)
        print(f"{form:<6}{wall:>12.4f}{user:>12.4f}{rss:>12.0f}")
    base_wall = med["base"][0]
    print("\nrelative to baseline (median wall):")
    for form in ("line", "full"):
        print(f"  {form}: x{med[form][0] / base_wall:.3f} "
              f"(+{(med[form][0] / base_wall - 1) * 100:.1f}%)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
