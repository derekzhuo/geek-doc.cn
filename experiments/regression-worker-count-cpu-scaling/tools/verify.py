#!/usr/bin/env python3
import csv
import sys
from collections import defaultdict
from pathlib import Path


def read_tsv(path):
    with path.open(newline="", encoding="utf-8") as handle:
        return list(csv.DictReader(handle, delimiter="\t"))


def main():
    if len(sys.argv) not in (2, 3):
        raise SystemExit("usage: verify.py RESULTS_DIR [MIN_ROUNDS]")
    outdir = Path(sys.argv[1])
    min_rounds = int(sys.argv[2]) if len(sys.argv) == 3 else 3
    errors = []
    runs = {}
    by_workers = defaultdict(set)
    raw = outdir / "raw"

    for path in sorted(raw.glob("run-*.tsv")):
        rows = read_tsv(path)
        if len(rows) != 1:
            errors.append(f"{path.name}: expected exactly one run row")
            continue
        run = rows[0]
        tag = run["tag"]
        if tag in runs:
            errors.append(f"duplicate tag {tag}")
        runs[tag] = run
        workers = int(run["workers"])
        round_no = int(run["round"])
        by_workers[workers].add(round_no)
        if run["status"] != "OK" or run["failed"] != "0" or run["signature_mismatch"] != "0":
            errors.append(f"{tag}: normal run was not clean")
        if run["digest"] != run["expected_digest"]:
            errors.append(f"{tag}: aggregate digest differs from manifest")

        test_path = raw / f"tests-{tag}.tsv"
        if not test_path.exists():
            errors.append(f"{tag}: missing {test_path.name}")
            continue
        tests = read_tsv(test_path)
        expected_count = int(run["tests"])
        if len(tests) != expected_count:
            errors.append(f"{tag}: {len(tests)} test rows, expected {expected_count}")
        ids = [int(row["test"]) for row in tests]
        if sorted(ids) != list(range(1, expected_count + 1)):
            errors.append(f"{tag}: test IDs are not exactly 1..{expected_count}")
        for row in tests:
            if row["status"] != "ok":
                errors.append(f"{tag} test {row['test']}: status {row['status']}")
            if row["actual_sig"] != row["expected_sig"]:
                errors.append(f"{tag} test {row['test']}: signature mismatch")
            if int(row["workers"]) != workers or int(row["round"]) != round_no:
                errors.append(f"{tag} test {row['test']}: worker/round fields disagree")
            if float(row["wall_ms"]) <= 0:
                errors.append(f"{tag} test {row['test']}: non-positive wall time")

    if not runs:
        errors.append("no normal runs found")
    all_rounds = set().union(*by_workers.values()) if by_workers else set()
    for workers, rounds in sorted(by_workers.items()):
        if len(rounds) < min_rounds:
            errors.append(f"workers={workers}: only {len(rounds)} rounds, need {min_rounds}")
        if rounds != all_rounds:
            errors.append(f"workers={workers}: rounds {sorted(rounds)} differ from matrix {sorted(all_rounds)}")

    digests = {run["digest"] for run in runs.values()}
    if len(digests) > 1:
        errors.append(f"normal matrix has {len(digests)} different result digests")

    negative_expectations = {
        "neg-exit": ("failed", "1"),
        "neg-signature": ("signature_mismatch", "1"),
    }
    for name, (field, expected_value) in negative_expectations.items():
        base = outdir / "negative" / name
        rc_path = base.with_suffix(".rc")
        run_path = outdir / "negative" / f"run-{name}.tsv"
        if not rc_path.exists() or rc_path.read_text().strip() != "1":
            errors.append(f"{name}: runner exit code was not 1")
        if not run_path.exists():
            errors.append(f"{name}: missing run TSV")
            continue
        rows = read_tsv(run_path)
        if len(rows) != 1:
            errors.append(f"{name}: expected one run row")
            continue
        run = rows[0]
        if run["status"] != "REJECTED" or run[field] != expected_value:
            errors.append(f"{name}: expected REJECTED with {field}=1, got "
                          f"status={run['status']} {field}={run[field]}")

    if errors:
        for error in errors[:30]:
            print(f"FAIL {error}")
        if len(errors) > 30:
            print(f"... and {len(errors) - 30} more errors")
        print(f"VERIFY FAILED errors={len(errors)}")
        return 1

    test_count = sum(int(run["tests"]) for run in runs.values())
    print(f"normal_runs={len(runs)}")
    print(f"normal_test_executions={test_count}")
    print(f"worker_levels={','.join(str(w) for w in sorted(by_workers))}")
    print(f"rounds_per_level={min(len(v) for v in by_workers.values())}")
    print("failed=0")
    print("signature_mismatch=0")
    print(f"unique_digests={len(digests)}")
    print("negative_exit_failure=detected rc=1 failed=1")
    print("negative_bad_signature=detected rc=1 signature_mismatch=1")
    print("VERIFY ALL-OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
