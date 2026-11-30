#!/usr/bin/env python3
import argparse
import collections
import pathlib
import sys

EXPECTED = {"two_state": 32, "four_state": 8, "fault": 32, "recovered": 32}

def fail(code, detail):
    print(f"{code}: {detail}")
    return 1

def validate(path, run_id):
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except OSError as exc:
        return fail("MISSING_RESULT", str(exc))
    if not lines or not lines[-1].startswith("COMPLETE "):
        return fail("TRUNCATED_RESULT", "missing final COMPLETE record")
    complete = dict(field.split("=", 1) for field in lines[-1].split()[1:])
    if complete.get("run_id") != run_id:
        return fail("STALE_RUN_ID", f"expected={run_id} actual={complete.get('run_id')}")
    for suite, count in EXPECTED.items():
        if complete.get(suite) != str(count):
            return fail("TRUNCATED_RESULT", f"incomplete COMPLETE counts for {suite}")
    rows = [line for line in lines if line.startswith("RESULT ")]
    seen = set()
    counts = collections.Counter()
    for line in rows:
        fields = dict(field.split("=", 1) for field in line.split()[1:])
        if fields.get("run_id") != run_id:
            return fail("STALE_RUN_ID", f"expected={run_id} actual={fields.get('run_id')}")
        try:
            key = (fields["suite"], int(fields["vector"]))
        except (KeyError, ValueError):
            return fail("MALFORMED_RESULT", line)
        if key in seen:
            return fail("DUPLICATE_RESULT", f"suite={key[0]} vector={key[1]}")
        seen.add(key)
        counts[key[0]] += 1
    for suite, expected_count in EXPECTED.items():
        if counts[suite] != expected_count:
            return fail("TRUNCATED_RESULT", f"suite={suite} expected={expected_count} actual={counts[suite]}")
        expected_vectors = set(range(expected_count))
        actual_vectors = {vector for name, vector in seen if name == suite}
        if actual_vectors != expected_vectors:
            return fail("TRUNCATED_RESULT", f"non-contiguous vectors in {suite}")
    fault_failures = sorted(
        int(dict(field.split("=", 1) for field in line.split()[1:])["vector"])
        for line in rows if " suite=fault " in f" {line} " and " status=FAIL" in line
    )
    if fault_failures != [26, 27, 28, 29]:
        return fail("FAULT_SIGNATURE", f"expected=[26, 27, 28, 29] actual={fault_failures}")
    print("RESULTS_PASS run_id=%s two_state=32 four_state=8 fault=32 recovered=32 fault_mismatches=26,27,28,29" % run_id)
    return 0

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("path", type=pathlib.Path)
    parser.add_argument("run_id")
    args = parser.parse_args()
    sys.exit(validate(args.path, args.run_id))
