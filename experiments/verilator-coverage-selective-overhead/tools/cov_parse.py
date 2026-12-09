#!/usr/bin/env python3
"""按 page 字段分类统计 coverage .dat 的计数点总数与命中数。

.dat 行用 0x02 分隔字段，page 字段的下一个字段是页类型
（v_line / v_branch / v_toggle 前缀），行尾整数是命中次数。
用法：cov_parse.py a.dat b.dat ...
"""
import sys
from collections import defaultdict


def parse(path: str):
    stats = defaultdict(lambda: [0, 0])  # page 前缀 -> [总数, 命中数]
    with open(path, "rb") as fh:
        for raw in fh:
            if not raw.startswith(b"C "):
                continue
            fields = raw.split(b"\x02")
            page = b""
            for idx, field in enumerate(fields):
                if field.endswith(b"page") and idx + 1 < len(fields):
                    page = fields[idx + 1]
                    break
            key = page.split(b"/", 1)[0].decode("ascii", "replace")
            count = int(raw.rstrip().rsplit(b" ", 1)[1])
            stats[key][0] += 1
            if count > 0:
                stats[key][1] += 1
    return stats


def main() -> int:
    merged = defaultdict(lambda: [0, 0])
    for path in sys.argv[1:]:
        for key, (total, hit) in parse(path).items():
            merged[key][0] += total
            merged[key][1] += hit
    if not merged:
        print("NO_COVERAGE_POINTS")
        return 1
    print(f"{'page':<10}{'covered':>10}{'total':>10}{'percent':>10}")
    for key in sorted(merged):
        total, hit = merged[key]
        pct = 100.0 * hit / total if total else 0.0
        print(f"{key:<10}{hit:>10}{total:>10}{pct:>9.2f}%")
    return 0


if __name__ == "__main__":
    sys.exit(main())
