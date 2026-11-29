#!/usr/bin/env python3
import csv
import re
import sys
from pathlib import Path

NODES = ["clk", "gclk"] + [f"d{i}" for i in range(4)] + [f"q{i}" for i in range(4)] + [f"inv{i}" for i in range(4)]
CATEGORIES = {"clk": "clock", "gclk": "clock"}
CATEGORIES.update({f"d{i}": "input" for i in range(4)})
CATEGORIES.update({f"q{i}": "state" for i in range(4)})
CATEGORIES.update({f"inv{i}": "internal" for i in range(4)})


def reference(fault=False):
    d = 0
    ce_q = 0
    gated_q = 0
    counts = {"ce": {n: 0 for n in NODES}, "gated": {n: 0 for n in NODES}, "fault": {n: 0 for n in NODES}}
    active = 0
    for cycle in range(32):
        new_d = ((cycle * 7) ^ (cycle >> 1) ^ 3) & 15
        enabled = cycle % 4 != 0
        for bit in range(4):
            if ((d ^ new_d) >> bit) & 1:
                for variant in counts:
                    counts[variant][f"d{bit}"] += 1
        d = new_d
        old_ce = ce_q
        old_gated = gated_q
        if enabled:
            ce_q = d
            gated_q = d
            active += 1
        if fault and not enabled and cycle in (4, 8, 12):
            gated_q = d
        for bit in range(4):
            if ((old_ce ^ ce_q) >> bit) & 1:
                counts["ce"][f"q{bit}"] += 1
                counts["ce"][f"inv{bit}"] += 1
            if ((old_gated ^ gated_q) >> bit) & 1:
                variant = "fault" if fault else "gated"
                counts[variant][f"q{bit}"] += 1
                counts[variant][f"inv{bit}"] += 1
    for variant in counts:
        counts[variant]["clk"] = 64
        counts[variant]["gclk"] = 64 if variant == "ce" else active * 2
    if fault:
        counts["fault"]["gclk"] += 6
    return counts


EXPECTED = reference()
FAULT_EXPECTED = reference(fault=True)["fault"]


def read_exit(root, name):
    text = (root / f"{name}.exit").read_text().strip()
    if not re.fullmatch(r"[0-9]+", text):
        raise AssertionError(f"{name}: malformed exit code {text!r}")
    return int(text)


def read_csv(root, name):
    path = root / f"{name}.csv"
    if not path.exists() or path.stat().st_size == 0:
        raise AssertionError(f"{name}: empty or missing CSV")
    with path.open(newline="") as handle:
        reader = csv.DictReader(handle)
        if reader.fieldnames != ["variant", "node", "category", "toggles"]:
            raise AssertionError(f"{name}: wrong CSV header {reader.fieldnames}")
        rows = list(reader)
    if len(rows) != len(NODES) or [r["node"] for r in rows] != NODES:
        raise AssertionError(f"{name}: node list or order differs")
    expected_variant = "ce" if name == "ce" else "gated"
    result = {}
    for row in rows:
        if row["variant"] != expected_variant or row["category"] != CATEGORIES[row["node"]]:
            raise AssertionError(f"{name}: wrong variant/category in {row}")
        if not re.fullmatch(r"[0-9]+", row["toggles"]):
            raise AssertionError(f"{name}: non-integer count in {row}")
        result[row["node"]] = int(row["toggles"])
    return result


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def main():
    root = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    exits = {name: read_exit(root, name) for name in ("ce", "gated", "fault", "recovery")}
    require(exits == {"ce": 0, "gated": 0, "fault": 1, "recovery": 0}, f"wrong exits: {exits}")
    actual = {name: read_csv(root, name) for name in exits}
    require(actual["ce"] == EXPECTED["ce"], f"ce counts differ: {actual['ce']} != {EXPECTED['ce']}")
    require(actual["gated"] == EXPECTED["gated"], f"gated counts differ: {actual['gated']} != {EXPECTED['gated']}")
    require(actual["fault"] == FAULT_EXPECTED, f"fault counts differ: {actual['fault']} != {FAULT_EXPECTED}")
    require(actual["recovery"] == actual["gated"], "recovery must exactly repeat gated CSV")
    require(actual["ce"] != actual["fault"], "fault must change measured activity")

    for name in ("ce", "gated", "recovery"):
        log = (root / f"{name}.log").read_text()
        variant = "ce" if name == "ce" else "gated"
        require(f"TEST_PASS variant={variant} cycles=32 active_cycles=24 behavior_errors=0 count_errors=0" in log,
                f"{name}: missing exact pass signature")
        require("TEST_FAIL" not in log and "BEHAVIOR_FAIL" not in log and "COUNT_FAIL" not in log,
                f"{name}: unexpected failure marker")
    fault_log = (root / f"fault.log").read_text()
    differing = sum(actual["fault"][n] != EXPECTED["gated"][n] for n in NODES)
    signature = f"TEST_FAIL variant=gated cycles=32 active_cycles=24 behavior_errors=3 count_errors={differing}"
    require(signature in fault_log, f"fault: missing exact signature {signature}")
    require(fault_log.count("BEHAVIOR_FAIL") == 3, "fault: expected exactly three behavior failures")
    require("%Error" not in (root / "recovery.log").read_text(), "recovery: simulator error remains")

    for name in exits:
        print(f"VALIDATE_PASS name={name} exit={exits[name]} rows={len(NODES)}")
    print(f"FAULT_CAUGHT behavior_errors=3 count_errors={differing} gclk={actual['fault']['gclk']}")
    print(f"RECOVERY_EXACT nodes={len(NODES)} original_failures_cleared=yes")


if __name__ == "__main__":
    try:
        main()
    except (AssertionError, FileNotFoundError) as exc:
        print(f"VALIDATE_FAIL {exc}", file=sys.stderr)
        sys.exit(1)
