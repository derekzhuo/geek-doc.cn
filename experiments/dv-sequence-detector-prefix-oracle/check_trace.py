#!/usr/bin/env python3
"""Check only observable traces against an independent string-suffix model."""

import re
import sys
from pathlib import Path

TRACE_RE = re.compile(r"^TRACE step=(\d+) rst_n=([01]) bit=([01]) detect=([01])$")
END_RE = re.compile(r"^TRACE_END steps=(\d+)$")


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: python3 check_trace.py <trace-log>")

    lines = Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()
    history = ""
    expected_hits = 0
    actual_hits = 0
    accepted = 0
    resets = 0
    mismatches = 0
    next_step = 0
    end_steps = None

    for line in lines:
        end_match = END_RE.match(line)
        if end_match:
            end_steps = int(end_match.group(1))
            continue

        match = TRACE_RE.match(line)
        if not match:
            continue
        step, rst_text, bit_text, detect_text = match.groups()
        step = int(step)
        rst_n = int(rst_text)
        bit = int(bit_text)
        actual = int(detect_text)

        if step != next_step:
            print(f"FORMAT_ERROR expected_step={next_step} actual_step={step}")
            mismatches += 1
        next_step = step + 1

        if rst_n == 0:
            history = ""
            resets += 1
            expected = 0
            print(f"EVENT reset_clear step={step} history=<empty>")
        else:
            history += str(bit)
            accepted += 1
            expected = int(history.endswith("1101"))

        if expected:
            expected_hits += 1
            print(f"EVENT expected_hit step={step} history={history}")
        if actual:
            actual_hits += 1

        if step == 2:
            print(f"BOUNDARY leading_zero step={step} expected={expected} actual={actual}")
        if step == 15:
            print(
                f"BOUNDARY no_cross_reset step={step} history={history} "
                f"expected={expected} actual={actual}"
            )
        if actual != expected:
            mismatches += 1
            print(
                f"MISMATCH step={step} rst_n={rst_n} bit={bit} actual={actual} "
                f"expected={expected} history={history if history else '<empty>'}"
            )

    if end_steps != next_step:
        print(f"FORMAT_ERROR trace_steps={next_step} trace_end={end_steps}")
        mismatches += 1

    print(
        f"SUMMARY steps={next_step} accepted={accepted} resets={resets} "
        f"expected_hits={expected_hits} actual_hits={actual_hits} mismatches={mismatches}"
    )
    print(f"RESULT {'PASS' if mismatches == 0 else 'FAIL'} steps={next_step} mismatches={mismatches}")
    raise SystemExit(0 if mismatches == 0 else 1)


if __name__ == "__main__":
    main()
