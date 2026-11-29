#!/usr/bin/env python3
"""Require the normal result and the complete injected-fault signature."""

import sys
from pathlib import Path

EXPECTED_GOOD = {
    "REF_SUMMARY cycles=67 valid=59 resets=4 accepted=5 intended_rejected=3",
    "CHECK side=good cycles=67 expected_accept=5 actual_accept=5 mismatches=0",
    "RESULT PASS side=good mismatches=0",
}
EXPECTED_FAULT = {
    "MISMATCH side=fault kind=missing cycle=31 expected=b5 actual=none",
    "MISMATCH side=fault kind=unexpected cycle=61 expected=none actual=90",
    "MISMATCH side=fault kind=missing cycle=65 expected=69 actual=none",
    "CHECK side=fault cycles=67 expected_accept=5 actual_accept=4 mismatches=3",
    "RESULT FAIL side=fault mismatches=3",
}


def require_lines(path, required):
    lines = set(path.read_text(encoding="ascii").splitlines())
    missing = required - lines
    if missing:
        for line in sorted(missing):
            print(f"AUDIT_MISSING {line}")
        raise SystemExit(1)


def main():
    good = Path(sys.argv[1])
    fault = Path(sys.argv[2])
    require_lines(good, EXPECTED_GOOD)
    require_lines(fault, EXPECTED_FAULT)
    print("AUDIT good_errors=0 fault_errors=3 expected_accept=5 "
          "good_accept=5 fault_accept=4 expected_reject=3")
    print("RUN_PASS normal=0_errors injected_fault=3_precise_errors")


if __name__ == "__main__":
    main()
