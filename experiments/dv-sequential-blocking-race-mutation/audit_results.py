#!/usr/bin/env python3
"""Audit raw statuses, complete traces, exact fault cycles, and recovery data."""

import re
import sys
from pathlib import Path

EXPECTED_CYCLES = set(range(2, 13))
EXPECTED_PAIRS = ({(cycle, "pipe2") for cycle in EXPECTED_CYCLES} |
                  {(cycle, "swap_b") for cycle in (2, 4, 5, 7, 10, 12)} |
                  {(cycle, "swap_a") for cycle in (3, 6, 8, 9, 11)})


def require(condition, message):
    if not condition:
        print(f"AUDIT_FAIL {message}")
        raise SystemExit(1)


def main():
    root = Path(__file__).resolve().parent / "results"
    status = {}
    for line in (root / "status.env").read_text(encoding="utf-8").splitlines():
        key, value = line.split("=", 1)
        status[key] = int(value)
    require(status == {
        "NORMAL_VVP": 0, "NORMAL_CHECK": 0,
        "FAULT_VVP": 0, "FAULT_CHECK": 1,
        "RECOVERY_VVP": 0, "RECOVERY_CHECK": 0,
    }, f"raw_status_{status}")

    normal = (root / "normal.trace").read_text(encoding="utf-8")
    recovery = (root / "recovery.trace").read_text(encoding="utf-8")
    require(normal == recovery and normal, "normal_recovery_trace_difference")
    for name in ("normal", "fault", "recovery"):
        trace = (root / f"{name}.trace").read_text(encoding="utf-8").splitlines()
        require(sum(line.startswith("STATE ") for line in trace) == 12, f"{name}_state_rows")
        require(sum(line.startswith("ACTIVE_SAMPLE ") for line in trace) == 12, f"{name}_active_rows")
        require(sum(line.startswith("RACE_OBS ") for line in trace) == 1, f"{name}_race_rows")
        require(trace.count("SIM_COMPLETE cycles=12") == 1, f"{name}_completion")

    fault_check = (root / "fault.check").read_text(encoding="utf-8").splitlines()
    mismatch_re = re.compile(r"MISMATCH cycle=(\d+) field=(\w+) expected=[0-9a-f]{2} actual=[0-9a-f]{2}$")
    parsed = [mismatch_re.fullmatch(line) for line in fault_check if line.startswith("MISMATCH ")]
    require(len(parsed) == 22 and all(parsed), "fault_mismatch_rows")
    require({(int(m.group(1)), m.group(2)) for m in parsed} == EXPECTED_PAIRS,
            "fault_cycle_field_set")
    require(any("mode=fault cycles=12 fields=48 errors=22" in line for line in fault_check),
            "fault_summary")
    for name in ("normal", "recovery"):
        text = (root / f"{name}.check").read_text(encoding="utf-8")
        require(f"CHECK_SUMMARY mode={name} cycles=12 fields=48 errors=0" in text,
                f"{name}_summary")
    print("AUDIT_PASS traces=3 cycles_per_trace=12 fields_per_cycle=4 "
          "fault_cycles=2,3,4,5,6,7,8,9,10,11,12 fault_errors=22 raw_fault_check=1")


if __name__ == "__main__":
    sys.exit(main())
