#!/usr/bin/env python3
"""Compact transcript summary for the xo-031 lifecycle trace and verifier."""

import re
import subprocess
import sys
from pathlib import Path


def main():
    results = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    lines = (results / "state-probe-cp1.log").read_text().splitlines()
    trace = next(l for l in lines if l.startswith("XO031_TRACE "))
    evts = [l for l in lines if l.startswith("XO031_EVT ")]
    done = next(l for l in lines if l.startswith("XO031_DONE "))
    m = re.search(r"n=(\d+) child=(\d+) waitstatus=(\d+)", trace)
    print(f"XO031_TRACE n={m.group(1)} child={m.group(2)} waitstatus={m.group(3)}")
    for l in evts:
        mm = re.search(r"seq=(\d+) child=(\d+) (\w+)->(\w+)", l)
        print(f"seq={mm.group(1):>3}  {mm.group(3)} -> {mm.group(4)}")
    print(done)
    proc = subprocess.run(
        [sys.executable, str(Path(__file__).with_name("verify_results.py")), str(results)],
        text=True,
        capture_output=True,
    )
    sys.stdout.write(proc.stdout)
    return proc.returncode


if __name__ == "__main__":
    sys.exit(main())
