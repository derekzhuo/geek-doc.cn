#!/usr/bin/env python3
"""Derive SystemVerilog addition results independently from parsed observations."""

from __future__ import annotations

import re
import sys
from pathlib import Path

FAMILIES = {
    "ss4": (4, 4, 1, 1, 4),
    "uu4": (4, 4, 0, 0, 4),
    "ss8": (8, 8, 1, 1, 8),
    "uu8": (8, 8, 0, 0, 8),
    "ss48": (4, 8, 1, 1, 8),
    "ss84": (8, 4, 1, 1, 8),
    "uu48": (4, 8, 0, 0, 8),
    "uu84": (8, 4, 0, 0, 8),
    "su4": (4, 4, 1, 0, 4),
    "us4": (4, 4, 0, 1, 4),
    "su48": (4, 8, 1, 0, 8),
    "us48": (8, 4, 0, 1, 8),
    "cast4": (4, 4, 1, 0, 4),
}
EXPECTED_COUNTS = {name: (4 if name == "cast4" else 3) for name in FAMILIES}
FIELDS = {
    "id", "family", "aw", "bw", "as", "bs", "a", "b",
    "native", "wide", "self",
}


def mask(width: int) -> int:
    return (1 << width) - 1


def integer_value(raw: int, width: int, signed: bool) -> int:
    raw &= mask(width)
    if signed and raw & (1 << (width - 1)):
        return raw - (1 << width)
    return raw


def extend(raw: int, old_width: int, new_width: int, signed: bool) -> int:
    return integer_value(raw, old_width, signed) & mask(new_width)


def add(a: int, aw: int, b: int, bw: int, signed: bool, context_width: int) -> int:
    """Size context-determined operands first, then perform the addition."""
    width = max(aw, bw, context_width)
    ae = extend(a, aw, width, signed)
    be = extend(b, bw, width, signed)
    return (ae + be) & mask(width)


def expected(record: dict[str, str]) -> dict[str, int]:
    family = record["family"]
    aw, bw, as_signed, bs_signed, native_width = FAMILIES[family]
    a = int(record["a"], 16)
    b = int(record["b"], 16)
    if a > mask(aw) or b > mask(bw):
        raise ValueError(f"input exceeds declared width: {record['id']}")

    if family == "cast4":
        return {
            "native": add(a, 4, b, 4, False, 16),
            "wide": add(a, 4, b, 4, True, 16),
            "self": add(a, 4, b, 4, False, 16),
        }

    expression_signed = bool(as_signed and bs_signed)
    return {
        "native": add(a, aw, b, bw, expression_signed, native_width),
        "wide": add(a, aw, b, bw, expression_signed, 16),
        # Concatenation makes its addition operand self-determined. The native
        # sum is therefore truncated first and the concatenation zero-extended.
        "self": add(a, aw, b, bw, expression_signed, native_width),
    }


def fail(message: str) -> None:
    raise ValueError(message)


def validate(path: Path) -> tuple[int, int]:
    text = path.read_text(encoding="utf-8")
    if not text.strip():
        fail("empty log")

    records: list[dict[str, str]] = []
    summaries: list[int] = []
    for line_number, line in enumerate(text.splitlines(), 1):
        if line.startswith("OBS "):
            record: dict[str, str] = {}
            for token in line.split()[1:]:
                if "=" not in token:
                    fail(f"line {line_number}: malformed token {token!r}")
                key, value = token.split("=", 1)
                if key in record:
                    fail(f"line {line_number}: duplicate key {key}")
                record[key] = value
            if set(record) != FIELDS:
                fail(f"line {line_number}: fields differ from required schema")
            records.append(record)
        elif line.startswith("SIM_SUMMARY "):
            match = re.fullmatch(r"SIM_SUMMARY observations=(\d+)", line)
            if not match:
                fail(f"line {line_number}: malformed summary")
            summaries.append(int(match.group(1)))

    if not records:
        fail("no OBS records; summary text alone is not evidence")
    if len(summaries) != 1:
        fail(f"expected exactly one SIM_SUMMARY, found {len(summaries)}")
    if summaries[0] != len(records):
        fail(f"summary says {summaries[0]} observations, parsed {len(records)}")

    seen: set[str] = set()
    counts = {name: 0 for name in FAMILIES}
    mismatches = 0
    comparisons = 0
    for record in records:
        ident = record["id"]
        family = record["family"]
        if ident in seen:
            fail(f"duplicate observation id {ident}")
        seen.add(ident)
        if family not in FAMILIES:
            fail(f"{ident}: unknown family {family}")
        counts[family] += 1
        aw, bw, as_signed, bs_signed, _ = FAMILIES[family]
        actual_shape = tuple(int(record[key]) for key in ("aw", "bw", "as", "bs"))
        if actual_shape != (aw, bw, as_signed, bs_signed):
            fail(f"{ident}: operand shape does not match family")
        if ident != f"{family}_{counts[family] - 1}":
            fail(f"{ident}: unexpected observation sequence")

        predictions = expected(record)
        for field, predicted in predictions.items():
            comparisons += 1
            try:
                actual = int(record[field], 16)
            except ValueError:
                fail(f"{ident}: {field} is not a known hexadecimal value")
            if actual != predicted:
                mismatches += 1
                print(
                    f"MISMATCH id={ident} field={field} "
                    f"expected={predicted:x} actual={actual:x}"
                )

    if counts != EXPECTED_COUNTS:
        fail(f"family counts differ: expected {EXPECTED_COUNTS}, actual {counts}")
    if mismatches:
        print(f"CHECK_FAIL observations={len(records)} comparisons={comparisons} mismatches={mismatches}")
        return len(records), mismatches
    print(f"CHECK_PASS observations={len(records)} comparisons={comparisons} mismatches=0")
    return len(records), 0


def main() -> int:
    if len(sys.argv) != 2:
        print(f"usage: {sys.argv[0]} SIMULATION_LOG", file=sys.stderr)
        return 2
    try:
        _, mismatches = validate(Path(sys.argv[1]))
    except (OSError, UnicodeError, ValueError) as error:
        print(f"CHECK_REJECT {error}", file=sys.stderr)
        return 1
    return 1 if mismatches else 0


if __name__ == "__main__":
    raise SystemExit(main())
