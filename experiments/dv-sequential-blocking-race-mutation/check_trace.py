#!/usr/bin/env python3
"""Independently rebuild every sequential state from the input schedule."""

import re
import sys
from pathlib import Path

INPUTS = {
    1: (0, 0x00, 0x00),
    2: (1, 0x11, 0xA1),
    3: (1, 0x22, 0xB2),
    4: (1, 0x33, 0xC3),
    5: (0, 0x44, 0xD4),
    6: (1, 0x55, 0xE5),
    7: (1, 0x66, 0xF6),
    8: (1, 0x77, 0x07),
    9: (0, 0x88, 0x18),
    10: (1, 0x99, 0x29),
    11: (1, 0xAA, 0x3A),
    12: (1, 0xBB, 0x4B),
}
FIELDS = ("swap_a", "swap_b", "pipe1", "pipe2")
STATE_RE = re.compile(
    r"STATE cycle=(\d+) time=(\d+) rst_n=([01]) en=([01]) "
    r"din_a=([0-9a-f]{2}) din_b=([0-9a-f]{2}) "
    r"swap_a=([0-9a-f]{2}) swap_b=([0-9a-f]{2}) "
    r"pipe1=([0-9a-f]{2}) pipe2=([0-9a-f]{2})$"
)
ACTIVE_RE = re.compile(r"ACTIVE_SAMPLE cycle=(\d+) pipe2=([0-9a-f]{2})$")
RACE_RE = re.compile(r"RACE_OBS source=([01]) race_q=([01]) schedule_class=(old|new)$")


def fail(message):
    print(f"STRUCTURE_ERROR {message}")
    raise SystemExit(2)


def main():
    if len(sys.argv) != 3 or sys.argv[2] not in ("normal", "fault", "recovery"):
        raise SystemExit("usage: check_trace.py TRACE normal|fault|recovery")
    path, mode = Path(sys.argv[1]), sys.argv[2]
    lines = path.read_text(encoding="utf-8").splitlines()
    if not lines:
        fail("empty_trace")

    states = {}
    active = {}
    race = None
    race_safe = None
    for line in lines:
        match = STATE_RE.fullmatch(line)
        if match:
            values = match.groups()
            cycle = int(values[0])
            if cycle in states:
                fail(f"duplicate_cycle_{cycle}")
            states[cycle] = {
                "time": int(values[1]), "rst_n": int(values[2]),
                "en": int(values[3]), "din_a": int(values[4], 16),
                "din_b": int(values[5], 16),
                **{name: int(value, 16) for name, value in zip(FIELDS, values[6:])},
            }
        match = ACTIVE_RE.fullmatch(line)
        if match:
            cycle = int(match.group(1))
            if cycle in active:
                fail(f"duplicate_active_{cycle}")
            active[cycle] = int(match.group(2), 16)
        match = RACE_RE.fullmatch(line)
        if match:
            if race is not None:
                fail("duplicate_race")
            race = match.groups()
        if line.startswith("RACE_SAFE "):
            if race_safe is not None:
                fail("duplicate_race_safe")
            race_safe = line

    if set(states) != set(INPUTS) or len(states) != 12:
        fail(f"state_cycles_{sorted(states)}")
    if set(active) != set(INPUTS):
        fail(f"active_cycles_{sorted(active)}")
    if race is None or race_safe != "RACE_SAFE source=0 race_q=0":
        fail(f"race_observation_{race}_{race_safe}")
    if lines.count("SIM_COMPLETE cycles=12") != 1:
        fail("missing_or_duplicate_completion")
    if race[0] != "1" or race[2] != ("new" if race[1] == "1" else "old"):
        fail(f"inconsistent_race_{race}")

    ref = dict.fromkeys(FIELDS, 0)
    fault_ref = dict.fromkeys(FIELDS, 0)
    mismatches = []
    expected_mismatches = set()
    for cycle in range(1, 13):
        row = states[cycle]
        en, din_a, din_b = INPUTS[cycle]
        expected_inputs = (0 if cycle == 1 else 1, en, din_a, din_b)
        actual_inputs = (row["rst_n"], row["en"], row["din_a"], row["din_b"])
        if actual_inputs != expected_inputs:
            fail(f"input_mismatch_cycle_{cycle}")
        before = ref.copy()
        before_fault = fault_ref.copy()
        if cycle == 1:
            ref = {"swap_a": 0x12, "swap_b": 0x34, "pipe1": 0, "pipe2": 0}
            fault_ref = ref.copy()
        elif en:
            # All four correct RHS values come from the pre-edge snapshot.
            ref = {"swap_a": before["swap_b"], "swap_b": before["swap_a"],
                   "pipe1": din_a, "pipe2": before["pipe1"]}
            fault_ref = {"swap_a": before_fault["swap_b"],
                         "swap_b": before_fault["swap_b"],
                         "pipe1": din_a, "pipe2": din_a}
        for field in FIELDS:
            if fault_ref[field] != ref[field]:
                expected_mismatches.add((cycle, field))
            if mode == "fault" and row[field] != fault_ref[field]:
                fail(f"not_predicted_fault_cycle_{cycle}_field_{field}")
        for field in FIELDS:
            if row[field] != ref[field]:
                mismatches.append((cycle, field, ref[field], row[field]))
                print(f"MISMATCH cycle={cycle} field={field} expected={ref[field]:02x} actual={row[field]:02x}")
        if mode in ("normal", "recovery") and active[cycle] != before["pipe2"]:
            fail(f"active_nba_sample_cycle_{cycle}")

    actual_fault = {(cycle, field) for cycle, field, _, _ in mismatches}
    if mode == "fault" and actual_fault != expected_mismatches:
        fail(f"fault_set_{sorted(actual_fault)}")
    if mode in ("normal", "recovery") and mismatches:
        print(f"CHECK_SUMMARY mode={mode} cycles=12 fields=48 errors={len(mismatches)}")
        print(f"CHECK_FAIL mode={mode}")
        return 1
    if mode == "fault" and len(mismatches) != 22:
        fail(f"fault_error_count_{len(mismatches)}")

    fault_cycles = sorted({cycle for cycle, _ in actual_fault})
    fault_text = ",".join(map(str, fault_cycles)) if fault_cycles else "none"
    print(f"CHECK_SUMMARY mode={mode} cycles=12 fields=48 errors={len(mismatches)} "
          f"fault_cycles={fault_text} active_samples={len(active)} race_class={race[2]}")
    print(f"CHECK_{'FAIL' if mode == 'fault' else 'PASS'} mode={mode}")
    return 1 if mode == "fault" else 0


if __name__ == "__main__":
    sys.exit(main())
