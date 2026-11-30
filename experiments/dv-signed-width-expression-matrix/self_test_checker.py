#!/usr/bin/env python3
"""Exercise malformed evidence and a wrong observation count."""

from __future__ import annotations

import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent
CHECKER = ROOT / "check_results.py"


def checker_rc(path: Path) -> int:
    return subprocess.run(
        [sys.executable, str(CHECKER), str(path)],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=False,
    ).returncode


def main() -> int:
    if len(sys.argv) != 2:
        print(f"usage: {sys.argv[0]} BASELINE_LOG", file=sys.stderr)
        return 2
    baseline = Path(sys.argv[1]).read_text(encoding="utf-8")
    summary = f"SIM_SUMMARY observations={baseline.count('OBS id=')}"
    wrong = baseline.replace(summary, f"SIM_SUMMARY observations={baseline.count('OBS id=') + 1}")
    if wrong == baseline:
        print("NEGATIVE_TEST_FAIL could not construct wrong-count case", file=sys.stderr)
        return 1

    cases = {
        "empty": "",
        "summary_only": "SIM_SUMMARY observations=999\n",
        "wrong_count": wrong,
        "missing_observation": "\n".join(
            line for line in baseline.splitlines() if not line.startswith("OBS id=ss4_0 ")
        ) + "\n",
    }
    failures = 0
    with tempfile.TemporaryDirectory(prefix="signed-width-negative-") as directory:
        for name, content in cases.items():
            path = Path(directory) / f"{name}.log"
            path.write_text(content, encoding="utf-8")
            rc = checker_rc(path)
            print(f"NEGATIVE_REJECT name={name} rc={rc}")
            if rc == 0:
                failures += 1
    if failures:
        print(f"NEGATIVE_TEST_FAIL accepted={failures}")
        return 1
    print(f"NEGATIVE_TEST_PASS cases={len(cases)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
