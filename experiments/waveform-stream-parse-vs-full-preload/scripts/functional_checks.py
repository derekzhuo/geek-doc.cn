#!/usr/bin/env python3
"""Check inclusive boundaries, negative queries, malformed input and exact output."""

import argparse
import subprocess
from pathlib import Path

HEADER = "WSTREAM1 signals=4 ticks=6 dt_ns=10 events=8\n"
RECORDS = [
    (0, 0, 10),
    (0, 1, 11),
    (10, 0, 20),
    (20, 0, 30),
    (20, 2, 31),
    (30, 0, 40),
    (40, 0, 50),
    (50, 0, 60),
]


def write_fixture(path: Path) -> None:
    path.write_text(
        HEADER + "".join(f"{ts},{signal},{value}\n" for ts, signal, value in RECORDS),
        encoding="ascii",
    )


def result_line(stdout: str) -> str:
    return next(line for line in stdout.splitlines() if line.startswith("RESULT "))


def run_query(binary: Path, path: Path, mode: str, label: str,
              signal: int, start: int, end: int, emit: Path | None = None):
    command = [
        str(binary), "query", "--file", str(path), "--mode", mode,
        "--label", label, "--signal", str(signal),
        "--start", str(start), "--end", str(end),
    ]
    if emit is not None:
        command += ["--emit", str(emit)]
    return subprocess.run(command, text=True, capture_output=True, check=False)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--binary", required=True, type=Path)
    parser.add_argument("--work", required=True, type=Path)
    args = parser.parse_args()
    args.work.mkdir(parents=True, exist_ok=True)
    fixture = args.work / "boundary.wstream"
    write_fixture(fixture)

    cases = [
        ("inclusive-boundaries", 0, 10, 40),
        ("other-signal", 2, 0, 50),
        ("missing-signal", 99, 0, 50),
        ("empty-gap", 0, 11, 19),
        ("outside-file", 0, 1000, 1010),
        ("single-timestamp", 0, 20, 20),
    ]
    for label, signal, start, end in cases:
        expected = [event for event in RECORDS
                    if event[1] == signal and start <= event[0] <= end]
        expected_text = "".join(f"{ts},{sig},{value}\n" for ts, sig, value in expected)
        results = {}
        for mode in ("full", "stream"):
            emit = args.work / f"{label}.{mode}.txt"
            completed = run_query(args.binary, fixture, mode, label,
                                  signal, start, end, emit)
            if completed.returncode != 0:
                raise SystemExit(f"{label}/{mode} rc={completed.returncode}: "
                                 f"{completed.stderr}")
            if emit.read_text(encoding="ascii") != expected_text:
                raise SystemExit(f"{label}/{mode} emitted wrong records")
            results[mode] = result_line(completed.stdout)
        if results["full"] != results["stream"]:
            raise SystemExit(f"{label}: A/B RESULT differs")
        print(f"FUNCTIONAL case={label} exact_records=yes modes_match=yes "
              f"count={len(expected)}")

    for mode in ("full", "stream"):
        rejected = run_query(args.binary, fixture, mode, "reversed", 0, 40, 10)
        if rejected.returncode != 2 or "invalid time window" not in rejected.stderr:
            raise SystemExit(f"reversed window not rejected for {mode}")
        print(f"FUNCTIONAL case=reversed-window mode={mode} rc=2 rejected=yes")

    truncated = args.work / "truncated.wstream"
    truncated.write_text(
        HEADER + "".join(f"{ts},{signal},{value}\n"
                         for ts, signal, value in RECORDS[:-1]),
        encoding="ascii",
    )
    malformed = args.work / "malformed.wstream"
    malformed.write_text(
        HEADER + "".join(f"{ts},{signal},{value}\n" for ts, signal, value in RECORDS)
        .replace("10,0,20", "10,not-a-signal,20"),
        encoding="ascii",
    )
    for name, path in (("truncated-count", truncated), ("malformed-record", malformed)):
        for mode in ("full", "stream"):
            rejected = run_query(args.binary, path, mode, name, 0, 0, 50)
            if rejected.returncode != 3:
                raise SystemExit(f"{name}/{mode} rc={rejected.returncode}, expected 3")
            print(f"FUNCTIONAL case={name} mode={mode} rc=3 rejected=yes")

    missing = run_query(args.binary, args.work / "does-not-exist.wstream",
                        "full", "missing-file", 0, 0, 1)
    if missing.returncode != 4:
        raise SystemExit("missing input file was not classified as rc=4")
    print("FUNCTIONAL case=missing-file mode=full rc=4 rejected=yes")
    print(f"FUNCTIONAL ALL-OK query_cases={len(cases)} "
          "negative_cases=reversed,truncated,malformed,missing-file")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
