#!/usr/bin/env python3
"""Check the small structural contract used by this experiment, not CDC signoff."""
import re
import sys
from pathlib import Path

if len(sys.argv) != 3:
    raise SystemExit("usage: structural_check.py <variant-name> <rtl-file>")

variant, filename = sys.argv[1:]
text = Path(filename).read_text(encoding="utf-8")
failures = 0
review = False


def report(rule, status, evidence):
    print(f"STRUCT_RULE variant={variant} rule={rule} status={status} evidence={evidence}")


registers = len(re.findall(r"\breg\s+sync[12]\s*;", text))
report("two_registers", "PASS" if registers == 2 else "FAIL", f"count={registers}")
failures += registers != 2

clocked = len(re.findall(r"always\s*@\(posedge\s+clk\s+or\s+negedge\s+rst_n\)", text))
report("destination_clock_and_reset", "PASS" if clocked == 1 else "FAIL", f"blocks={clocked}")
failures += clocked != 1

has_buffer = re.search(r"\bbuf\s+u_interstage_buffer\s*\(\s*sync2_d\s*,\s*sync1\s*\)", text) is not None
has_xor = re.search(r"assign\s+sync2_d\s*=\s*sync1\s*\^", text) is not None
has_enable = re.search(r"else\s+if\s*\(\s*en\s*\)", text) is not None
direct = re.search(r"(?:assign\s+sync2_d\s*=\s*sync1\s*;)|(?:sync2\s*<=\s*sync1\s*;)", text) is not None

if has_buffer:
    report("interstage_combination", "FAIL", "explicit_buf_between_sync1_and_sync2")
    failures += 1
elif has_xor:
    report("interstage_combination", "FAIL", "xor_between_sync1_and_sync2")
    failures += 1
elif direct:
    report("interstage_combination", "PASS", "sync2_d_directly_from_sync1")
else:
    report("interstage_combination", "FAIL", "no_direct_sync1_to_sync2_connection")
    failures += 1

if has_enable:
    review = True
    report("update_enable", "REVIEW", "both_stages_hold_when_en_is_low")
else:
    report("update_enable", "PASS", "updates_on_every_destination_edge")

if failures:
    print(f"STRUCT_RESULT variant={variant} status=FAIL failures={failures}")
    raise SystemExit(1)
if review:
    print(f"STRUCT_RESULT variant={variant} status=REVIEW failures=0")
    raise SystemExit(2)
print(f"STRUCT_RESULT variant={variant} status=PASS failures=0")
