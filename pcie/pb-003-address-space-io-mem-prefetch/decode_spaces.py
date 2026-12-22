#!/usr/bin/env python3
"""Summarize PCI address-space classes from a PB003 guest log (read-only)."""
import re
import sys

BAR_RE = re.compile(
    r"^PB003_BAR bdf=(\S+) bar=(\d+) space=(\S+) width=(\d+) "
    r"type_bits=(\d+) pref_bit=(\d+) raw_lo=(0x[0-9a-f]+) raw_hi=(0x[0-9a-f]+) "
    r"command=(0x[0-9a-f]+) start=(0x[0-9a-f]+) end=(0x[0-9a-f]+) "
    r"size=(\d+) flags=(0x[0-9a-f]+)"
)
FLAG_IO = 0x00000101
FLAG_MEM = 0x00000200
FLAG_PREFETCH = 0x00002000
FLAG_MEM_64 = 0x00100000


def main(path):
    counts = {"IO": 0, "MEM": 0, "PREF": 0}
    lines = []
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            m = BAR_RE.match(line.strip())
            if not m:
                continue
            (bdf, bar, space, width, type_bits, pref_bit, raw_lo, raw_hi,
             command, start, end, size, flags) = m.groups()
            flags_i = int(flags, 16)
            if end == "0x00000000" or flags_i == 0:
                continue
            expected = FLAG_IO if space == "IO" else FLAG_MEM
            if space == "PREF":
                expected |= FLAG_PREFETCH
            if int(width) == 64:
                expected |= FLAG_MEM_64
            ok = (flags_i & expected) == expected
            counts[space] += 1
            lines.append("bdf=%s bar=%s space=%-4s flags_consistent=%s" %
                         (bdf, bar, space, "yes" if ok else "no"))
            if not ok:
                print("PB003_FLAG_MISMATCH " + line.strip())
    print("PB003_SUMMARY " + " ".join("%s=%d" % (k, v) for k, v in counts.items()))
    for line in lines:
        print("PB003_CHECK " + line)
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print("usage: decode_spaces.py <guest.log>", file=sys.stderr)
        sys.exit(2)
    sys.exit(main(sys.argv[1]))
