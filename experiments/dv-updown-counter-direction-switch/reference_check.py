#!/usr/bin/env python3
"""Check a counter trace against an input-only wrap or saturation model."""

import argparse
import csv
from pathlib import Path
import sys

WIDTH = 4
MAX_COUNT = (1 << WIDTH) - 1
EXPECTED_STEPS = 49


def read_vectors(path):
    vectors = []
    with path.open(encoding="utf-8") as stream:
        for line_number, line in enumerate(stream, 1):
            fields = line.split()
            if len(fields) != 4:
                raise ValueError(f"malformed vector line {line_number}")
            vectors.append({
                "rst_n": int(fields[0]),
                "en": int(fields[1]),
                "dir_up": int(fields[2]),
                "tag": fields[3],
            })
    return vectors


def expected_history(vectors, spec):
    count = 0
    rows = []
    wrap_events = 0
    saturation_holds = 0
    for step, vector in enumerate(vectors, 1):
        before = count
        if not vector["rst_n"]:
            count = 0
        elif vector["en"]:
            if vector["dir_up"]:
                if before == MAX_COUNT:
                    if spec == "wrap":
                        count = 0
                        wrap_events += 1
                    else:
                        count = MAX_COUNT
                        saturation_holds += 1
                else:
                    count = before + 1
            else:
                if before == 0:
                    if spec == "wrap":
                        count = MAX_COUNT
                        wrap_events += 1
                    else:
                        count = 0
                        saturation_holds += 1
                else:
                    count = before - 1
        rows.append((step, count))
    return rows, wrap_events, saturation_holds


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--spec", choices=("wrap", "saturation"), required=True)
    parser.add_argument("--vectors", type=Path, required=True)
    parser.add_argument("--trace", type=Path, required=True)
    args = parser.parse_args()

    vectors = read_vectors(args.vectors)
    expected_rows, wrap_events, saturation_holds = expected_history(vectors, args.spec)
    with args.trace.open(newline="", encoding="utf-8") as stream:
        trace_rows = list(csv.DictReader(stream))

    if len(trace_rows) != EXPECTED_STEPS or len(vectors) != EXPECTED_STEPS:
        print(f"TRACE_STRUCTURE_FAIL vectors={len(vectors)} trace={len(trace_rows)} expected={EXPECTED_STEPS}")
        return 2

    errors = 0
    checks = 0
    for (step, expected), vector, trace in zip(expected_rows, vectors, trace_rows):
        metadata_ok = (
            int(trace["step"]) == step
            and trace["tag"] == vector["tag"]
            and int(trace["rst_n"]) == vector["rst_n"]
            and int(trace["en"]) == vector["en"]
            and int(trace["dir_up"]) == vector["dir_up"]
        )
        if not metadata_ok:
            print(f"TRACE_METADATA_FAIL step={step} tag={vector['tag']}")
            return 2
        actual = int(trace["count"])
        verdict = "PASS" if actual == expected else "FAIL"
        checks += 1
        if actual != expected:
            errors += 1
        print(
            f"STEP spec={args.spec} step={step} time_ns={trace['time_ns']} "
            f"tag={vector['tag']} rst_n={vector['rst_n']} en={vector['en']} "
            f"dir_up={vector['dir_up']} expected={expected} actual={actual} verdict={verdict}"
        )

    coverage = {
        "step_count": len(trace_rows),
        "reset_samples": sum(not v["rst_n"] for v in vectors),
        "disabled_samples": sum(v["rst_n"] and not v["en"] for v in vectors),
        "jitter_samples": sum(v["tag"].startswith("jitter_") for v in vectors),
        "wrap_events": wrap_events,
        "saturation_holds": saturation_holds,
    }
    required = {
        "step_count": 49,
        "reset_samples": 5,
        "disabled_samples": 8,
        "jitter_samples": 12,
        "wrap_events": 6 if args.spec == "wrap" else 0,
        "saturation_holds": 0 if args.spec == "wrap" else 2,
    }
    for name, actual in coverage.items():
        expected = required[name]
        checks += 1
        if actual != expected:
            errors += 1
            print(f"CHECK name={name} actual={actual} expected={expected} verdict=FAIL")

    status = "TEST_PASS" if errors == 0 else "TEST_FAIL"
    print(
        f"{status} spec={args.spec} checks={checks} errors={errors} "
        f"wrap_events={wrap_events} saturation_holds={saturation_holds}"
    )
    return 0 if errors == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
