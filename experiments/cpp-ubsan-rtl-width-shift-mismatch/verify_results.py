#!/usr/bin/env python3
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent

EXPECTED = {
    (0, 0x80, 0): 0x80,
    (0, 0xA5, 1): 0x4A,
    (0, 0x80, 1): 0x00,
    (0, 0xA5, 4): 0x50,
    (0, 0x01, 7): 0x80,
    (0, 0x01, 8): 0x00,
    (0, 0xFF, 31): 0x00,
    (0, 0x01, 32): 0x00,
    (0, 0x01, 63): 0x00,
    (1, 0x80, 1): 0x40,
    (1, 0xA5, 4): 0x0A,
    (1, 0xFF, 7): 0x01,
    (1, 0xFF, 8): 0x00,
    (1, 0x01, 32): 0x00,
    (1, 0x01, 63): 0x00,
    (2, 0x80, 0): 0x80,
    (2, 0x80, 1): 0xC0,
    (2, 0x81, 1): 0xC0,
    (2, 0x80, 4): 0xF8,
    (2, 0x7F, 1): 0x3F,
    (2, 0x7F, 8): 0x00,
    (2, 0x80, 7): 0xFF,
    (2, 0x80, 8): 0xFF,
    (2, 0x80, 31): 0xFF,
    (2, 0x80, 32): 0xFF,
    (2, 0x80, 63): 0xFF,
}


def parse_cases(name):
    cases = {}
    for line in (ROOT / "results" / name).read_text().splitlines():
        if not line.startswith("CASE "):
            continue
        _, op, value, count, result = line.split()
        key = (int(op), int(value, 16), int(count))
        assert key not in cases, f"duplicate case {key}"
        cases[key] = int(result, 16)
    return cases


fixed = parse_cases("fixed.out")
rtl = parse_cases("rtl.out")
naive = parse_cases("naive.out")

assert set(fixed) == set(EXPECTED), "fixed vector set mismatch"
assert set(rtl) == set(EXPECTED), "RTL vector set mismatch"
assert set(naive) == set(EXPECTED), "naive vector set mismatch"

for key, expected in EXPECTED.items():
    assert fixed[key] == expected, (key, fixed[key], expected)
    assert rtl[key] == expected, (key, rtl[key], expected)

mismatches = {key for key in EXPECTED if naive[key] != fixed[key]}
archived_x86_mismatches = {
    (2, 0x80, 1),
    (2, 0x81, 1),
    (2, 0x80, 4),
    (2, 0x80, 7),
    (2, 0x80, 8),
    (2, 0x80, 31),
    (2, 0x80, 32),
    (2, 0x80, 63),
    (0, 0x01, 32),
    (1, 0x01, 32),
}
if "--archived-x86" in sys.argv:
    assert mismatches == archived_x86_mismatches, (
        f"unexpected naive mismatch set: {sorted(mismatches)}"
    )

naive_ubsan = (ROOT / "results" / "naive-ubsan.log").read_text()
fixed_ubsan = (ROOT / "results" / "fixed-ubsan.log").read_text()
assert "runtime error: left shift of 255 by 31 places" in naive_ubsan, \
    "missing left-shift diagnostic"
assert re.search(r"shift (?:count >= width of type|exponent \d+ is too large)", naive_ubsan), \
    "missing shift-count diagnostic"
assert "ref_model.cpp" in naive_ubsan, "missing source frame"
assert "runtime error:" not in fixed_ubsan, "fixed model still reports UB"

conversion = (ROOT / "results" / "conversion.log").read_text().strip()
assert "explicit_signed=-128" in conversion, conversion

first_error = next(
    (line.strip() for line in naive_ubsan.splitlines() if "runtime error:" in line),
    "missing diagnostic",
)
print(first_error)
print(conversion)
if "--archived-x86" not in sys.argv:
    print("NOTE: exact naive mismatch fingerprint is checked only with --archived-x86")
print(
    f"VERIFY PASS: {len(EXPECTED)} vectors; fixed C++ and RTL match; "
    f"naive differs in {len(mismatches)} cases; fixed UBSan clean"
)
