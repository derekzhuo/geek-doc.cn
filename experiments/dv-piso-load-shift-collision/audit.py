#!/usr/bin/env python3
"""Accept only the previously derived, closed empty-start fault signature."""
from pathlib import Path
import sys

root = Path(__file__).resolve().parent
good = (root / "logs/good-check.log").read_text(encoding="ascii").splitlines()
fault = (root / "logs/fault-check.log").read_text(encoding="ascii").splitlines()
raw_exit = int(sys.argv[1])

required_good = {
    "REFERENCE side=good cycles=297 matrix_cases=32 completed_frames=4",
    "CHECK side=good checks=594 errors=0",
    "RESULT PASS side=good errors=0",
}
expected_fault = [
    "MISMATCH side=fault cycle=4 label=empty_l0s1 kind=value expected=bit0/valid0 actual=bit0/valid1",
    "MISMATCH side=fault cycle=262 label=collision_extra1 kind=value expected=bit0/valid0 actual=bit0/valid1",
    "MISMATCH side=fault cycle=274 label=last_window_extra1 kind=value expected=bit1/valid0 actual=bit0/valid1",
    "MISMATCH side=fault cycle=294 label=final_empty_shift0 kind=value expected=bit0/valid0 actual=bit0/valid1",
    "MISMATCH side=fault cycle=295 label=final_empty_shift1 kind=value expected=bit0/valid0 actual=bit0/valid1",
    "MISMATCH side=fault cycle=296 label=final_empty_shift2 kind=value expected=bit0/valid0 actual=bit0/valid1",
    "MISMATCH side=fault cycle=297 label=final_empty_shift3 kind=value expected=bit0/valid0 actual=bit0/valid1",
]
for line in required_good:
    if line not in good:
        raise SystemExit(f"AUDIT_FAIL missing_good={line}")
if raw_exit != 1:
    raise SystemExit(f"AUDIT_FAIL raw_exit={raw_exit} expected=1")
if fault[:7] != expected_fault:
    raise SystemExit(f"AUDIT_FAIL mismatch_prefix={fault[:7]}")
if len([line for line in fault if line.startswith("MISMATCH")]) != 7:
    raise SystemExit("AUDIT_FAIL fault_mismatch_count_not_7")
for line in (
    "CHECK side=fault checks=594 errors=7",
    "RESULT FAIL side=fault errors=7",
):
    if line not in fault:
        raise SystemExit(f"AUDIT_FAIL missing_fault={line}")
for cycle in (251, 259, 263, 270, 275, 282, 283, 290):
    if not any(f"cycle={cycle}" in line or f"first_cycle={cycle}" in line or f"last_cycle={cycle}" in line
               for line in good + fault):
        raise SystemExit(f"AUDIT_FAIL missing_frame_boundary={cycle}")
print(f"FAULT_SIGNATURE first={expected_fault[0]}")
print("FAULT_SIGNATURE total_mismatches=7 raw_exit=1 diagnostics=exact")
print("ALL_PASS normal_checks=594 normal_errors=0 matrix_cases=32 completed_frames=4 fault_checks=594 fault_errors=7")
