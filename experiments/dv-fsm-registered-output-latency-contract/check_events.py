#!/usr/bin/env python3
"""Check only black-box output events against the published timing contract."""

import argparse
import csv
import sys
from pathlib import Path

EXPECTED = {
    "comb": [
        (25, 1, 0), (30, 0, 1), (32, 1, 1), (35, 0, 0),
        (45, 1, 0), (55, 0, 0), (65, 1, 0), (70, 0, 1),
        (72, 1, 1), (85, 0, 0),
    ],
    "registered": [
        (35, 1, 0), (45, 0, 0), (55, 1, 0),
        (65, 0, 0), (75, 1, 0), (95, 0, 0),
    ],
}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--events", required=True, type=Path)
    args = parser.parse_args()

    events = {"comb": [], "registered": []}
    with args.events.open(newline="", encoding="utf-8") as stream:
        for row in csv.DictReader(stream, fieldnames=("impl", "time_ns", "value", "off_edge")):
            if row["impl"] not in events:
                print(f"FAIL unknown_impl={row['impl']}")
                return 2
            events[row["impl"]].append(tuple(int(row[key]) for key in ("time_ns", "value", "off_edge")))

    checks = 0
    errors = 0

    def compare(impl, index, field, actual, expected):
        nonlocal checks, errors
        checks += 1
        verdict = "PASS" if actual == expected else "FAIL"
        if actual != expected:
            errors += 1
        print(f"CHECK impl={impl} index={index} field={field} actual={actual} expected={expected} verdict={verdict}")

    for impl in ("comb", "registered"):
        actual_events = events[impl]
        expected_events = EXPECTED[impl]
        for index in range(max(len(actual_events), len(expected_events))):
            actual = actual_events[index] if index < len(actual_events) else (-1, -1, -1)
            expected = expected_events[index] if index < len(expected_events) else (-1, -1, -1)
            for field, actual_value, expected_value in zip(("time_ns", "value", "off_edge"), actual, expected):
                compare(impl, index + 1, field, actual_value, expected_value)
        compare(impl, 0, "event_count", len(actual_events), len(expected_events))
        compare(impl, 0, "off_edge_count", sum(event[2] for event in actual_events),
                sum(event[2] for event in expected_events))

    # Each actual registered edge event must be exactly one 10 ns cycle later
    # than the corresponding actual combinational edge event, with the same value.
    actual_comb_edges = [event for event in events["comb"] if event[2] == 0]
    actual_registered_edges = [event for event in events["registered"] if event[2] == 0]
    for index in range(max(len(actual_comb_edges), len(actual_registered_edges))):
        comb_event = actual_comb_edges[index] if index < len(actual_comb_edges) else (-1, -1, -1)
        registered_event = actual_registered_edges[index] if index < len(actual_registered_edges) else (-1, -1, -1)
        latency = registered_event[0] - comb_event[0] if -1 not in (registered_event[0], comb_event[0]) else -1
        compare("pair", index + 1, "latency_ns", latency, 10)
        compare("pair", index + 1, "value_match", registered_event[1], comb_event[1])

    status = "PASS" if errors == 0 else "FAIL"
    print(f"SUMMARY status={status} checks={checks} errors={errors} "
          f"comb_events={len(events['comb'])} registered_events={len(events['registered'])} "
          f"comb_off_edge={sum(event[2] for event in events['comb'])} "
          f"registered_off_edge={sum(event[2] for event in events['registered'])}")
    return 0 if errors == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
