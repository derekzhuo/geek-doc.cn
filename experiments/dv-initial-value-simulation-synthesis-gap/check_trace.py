#!/usr/bin/env python3
"""Check observed signal history against a fixed external test specification."""

import argparse
import pathlib
import re
import sys
import tempfile

EXPECTED = [
    (0, "1", "x"),
    (1, "1", "x"),
    (6, "0", "0"),
    (16, "1", "1"),
    (26, "0", "0"),
]
TRACE_RE = re.compile(
    r"^TRACE run=(\S+) time=(\d+) initial_q=([01x]) reset_q=([01x])$"
)


def failures(path: pathlib.Path, run_id: str, not_before: int) -> list[str]:
    if not path.is_file():
        return [f"missing trace file: {path}"]
    if path.stat().st_size == 0:
        return [f"empty trace file: {path}"]
    if int(path.stat().st_mtime) < not_before:
        return [f"stale trace file: {path}"]

    records = []
    for line in path.read_text(encoding="utf-8").splitlines():
        match = TRACE_RE.fullmatch(line)
        if match:
            records.append((match.group(1), int(match.group(2)),
                            match.group(3), match.group(4)))
    if not records:
        return ["no structured TRACE records; summaries and counters are ignored"]

    problems = []
    for index, expected in enumerate(EXPECTED):
        if index >= len(records):
            problems.append(f"missing observation index={index}")
            continue
        actual_run, actual_time, actual_initial, actual_reset = records[index]
        if actual_run != run_id:
            problems.append(
                f"stale run id at index={index}: got={actual_run} expected={run_id}")
        expected_time, expected_initial, expected_reset = expected
        actual = (actual_time, actual_initial, actual_reset)
        if actual != expected:
            problems.append(
                f"semantic mismatch index={index}: got={actual} expected={expected}")
    if len(records) != len(EXPECTED):
        problems.append(f"record count: got={len(records)} expected={len(EXPECTED)}")
    return problems


def check(path: pathlib.Path, run_id: str, not_before: int, label: str) -> int:
    problems = failures(path, run_id, not_before)
    for problem in problems:
        print(f"CHECK_FAIL label={label} reason={problem}")
    if problems:
        return 1
    print(f"TRACE_CHECK_OK label={label} observations={len(EXPECTED)} run={run_id}")
    return 0


def self_test() -> int:
    cases = 0
    with tempfile.TemporaryDirectory() as directory:
        root = pathlib.Path(directory)
        missing = root / "missing.log"
        cases += failures(missing, "new", 0).__len__() > 0

        empty = root / "empty.log"
        empty.write_text("", encoding="utf-8")
        cases += failures(empty, "new", 0).__len__() > 0

        valid_lines = [
            f"TRACE run=current time={time} initial_q={iq} reset_q={rq}"
            for time, iq, rq in EXPECTED
        ]
        stale = root / "stale.log"
        stale.write_text("\n".join(valid_lines).replace("current", "old") + "\n",
                         encoding="utf-8")
        cases += failures(stale, "current", 0).__len__() > 0

        fake = root / "fake-count.log"
        fake_lines = valid_lines.copy()
        fake_lines[3] = "TRACE run=current time=16 initial_q=0 reset_q=1"
        fake.write_text("SELF_REPORT checks=5 failures=0\n" +
                        "\n".join(fake_lines) + "\nTB_RESULT PASS\n",
                        encoding="utf-8")
        cases += failures(fake, "current", 0).__len__() > 0
    print(f"CHECKER_NEGATIVE_SELFTEST rejected={cases} expected=4")
    return 0 if cases == 4 else 1


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--trace", type=pathlib.Path)
    parser.add_argument("--run-id")
    parser.add_argument("--not-before", type=int, default=0)
    parser.add_argument("--label", default="trace")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if not args.trace or not args.run_id:
        parser.error("--trace and --run-id are required")
    return check(args.trace, args.run_id, args.not_before, args.label)


if __name__ == "__main__":
    sys.exit(main())
