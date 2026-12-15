#!/usr/bin/env python3
"""Validate completeness and internal consistency of a result directory."""
import argparse
import csv
import json
import re
import statistics
import sys
from collections import defaultdict
from pathlib import Path


def read_csv(path):
    with path.open(newline="", encoding="utf-8") as handle:
        return list(csv.DictReader(handle))


def fail(errors, message):
    errors.append(message)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--results",
        type=Path,
        default=Path(__file__).resolve().parent.parent / "results" / "raw",
    )
    args = parser.parse_args()
    root = args.results
    errors = []
    checks = 0

    manifest_path = root / "manifest.json"
    runs_path = root / "runs.csv"
    if not manifest_path.exists() or not runs_path.exists():
        print(f"FAIL: {root} lacks manifest.json or runs.csv")
        return 1
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    sizes = [int(x) for x in manifest["sizes"]]
    expected_rounds = int(manifest["rounds"])
    expected_cycles = int(manifest["cycles"])
    runs = read_csv(runs_path)
    by_group = defaultdict(list)
    for row in runs:
        by_group[(int(row["n"]), int(row["round"]))].append(row)
        if int(row["cycles"]) != expected_cycles:
            fail(errors, f"cycle mismatch: N={row['n']} r={row['round']}")
        if int(row["input_add"]) != 0:
            fail(errors, f"main input_add is not 0: N={row['n']}")
        if not re.fullmatch(r"[0-9a-f]{16}", row["signature"]):
            fail(errors, f"bad signature: N={row['n']} r={row['round']}")
        for key in ("gen_peak_kb", "compile_peak_kb", "link_peak_kb", "runtime_peak_kb"):
            if int(row[key]) <= 0:
                fail(errors, f"nonpositive {key}: N={row['n']} r={row['round']}")

    expected_keys = {(n, r) for n in sizes for r in range(1, expected_rounds + 1)}
    actual_keys = set(by_group)
    for key in sorted(expected_keys - actual_keys):
        fail(errors, f"missing run {key}")
    for key in sorted(actual_keys - expected_keys):
        fail(errors, f"unexpected run {key}")
    for key in sorted(expected_keys & actual_keys):
        if len(by_group[key]) != 1:
            fail(errors, f"duplicate run {key}: {len(by_group[key])} rows")
    if len(runs) != len(expected_keys):
        fail(errors, f"run row count {len(runs)} != expected {len(expected_keys)}")
    checks += 1
    print(f"CHECK matrix: expected {len(expected_keys)} runs, found {len(runs)} rows")

    for n in sizes:
        group = [r for r in runs if int(r["n"]) == n]
        signatures = {r["signature"] for r in group}
        if len(signatures) != 1:
            fail(errors, f"N={n} has non-deterministic signatures: {sorted(signatures)}")
        elif signatures:
            print(f"CHECK N={n}: {len(group)} rounds, signature={next(iter(signatures))}")
        for key in ("root_bytes", "generated_cpp_bytes", "lane_indices"):
            values = {r[key] for r in group if key in r}
            if len(values) > 1:
                fail(errors, f"N={n} has inconsistent {key} across rounds: {sorted(values)}")
        for r in group:
            if "lane_indices" in r and int(r["lane_indices"]) != n:
                fail(errors, f"generated lane indices {r['lane_indices']} != N={n}")
            if "state0_mentions" in r and int(r["state0_mentions"]) <= 0:
                fail(errors, f"state0 evidence missing for N={n}")
            log = root / "logs" / f"N{n:02d}" / f"r{int(r['round'])}-runtime.log"
            if not log.exists():
                fail(errors, f"missing runtime log: {log.relative_to(root)}")
            else:
                log_text = log.read_text(encoding="utf-8")
                run_match = re.search(
                    r"RUN lanes=\d+ cycles=\d+ input_add=0 signature=[0-9a-f]{16} "
                    r"self_peak_kb=(-?\d+)",
                    log_text,
                )
                launcher_match = re.search(
                    r"LAUNCHER_WAIT4 exit=0 peak_kb=(\d+) wall_s=([0-9.]+)",
                    log_text,
                )
                if not run_match:
                    fail(errors, f"bad RUN line: {log.relative_to(root)}")
                elif int(run_match.group(1)) != int(r["self_peak_kb"]):
                    fail(errors, f"self peak mismatch: {log.relative_to(root)}")
                if not launcher_match:
                    fail(errors, f"missing clean launcher wait4: {log.relative_to(root)}")
                elif int(launcher_match.group(1)) != int(r["runtime_peak_kb"]):
                    fail(errors, f"launcher peak mismatch: {log.relative_to(root)}")
                if launcher_match and abs(float(launcher_match.group(2)) - float(r["runtime_wall_s"])) > 0.000001:
                    fail(errors, f"launcher wall time mismatch: {log.relative_to(root)}")
            structure = root / "logs" / f"N{n:02d}" / f"r{int(r['round'])}-root-fields.txt"
            if not structure.exists():
                fail(errors, f"missing generated-state evidence: N={n} r={r['round']}")
    checks += 1

    if len(sizes) >= 2:
        first = min(sizes)
        last = max(sizes)
        first_rows = [r for r in runs if int(r["n"]) == first]
        last_rows = [r for r in runs if int(r["n"]) == last]
        if first_rows and last_rows:
            first_root = int(first_rows[0]["root_bytes"])
            last_root = int(last_rows[0]["root_bytes"])
            if last_root <= first_root:
                fail(errors, f"root object did not grow: {first_root} -> {last_root}")
            print(f"CHECK state scale: root_bytes N={first} {first_root} -> N={last} {last_root}")
        else:
            fail(errors, "cannot check state scale because an endpoint size is missing")

    if 16 in sizes:
        control_path = root / "input-control.csv"
        if not control_path.exists():
            fail(errors, "missing input-change control for N=16")
        else:
            controls = read_csv(control_path)
            if len(controls) != 1 or int(controls[0]["input_add"]) != 1:
                fail(errors, "input-control.csv must contain one input_add=1 run")
            else:
                baseline = next(r for r in runs if int(r["n"]) == 16 and int(r["round"]) == 1)
                if controls[0]["signature"] == baseline["signature"]:
                    fail(errors, "input change did not change signature")
                print(
                    "CHECK input control: baseline "
                    f"{baseline['signature']} -> changed {controls[0]['signature']}"
                )
        checks += 1

    probes = read_csv(root / "compiler-processes.csv")
    probe_groups = defaultdict(list)
    for p in probes:
        if int(p["exit_code"]) != 0:
            fail(errors, f"failed compiler probe: {p}")
        probe_groups[(int(p["n"]), int(p["round"]))].append(p)
    for key in expected_keys:
        tools = {p["tool"] for p in probe_groups[key]}
        if "cc1plus" not in tools:
            fail(errors, f"no cc1plus probe for {key}")
        if not ({"ld", "collect2"} & tools):
            fail(errors, f"no linker probe for {key}")
        row = by_group.get(key, [{}])[0]
        if row:
            compile_peak = max(
                int(p["maxrss_kb"]) for p in probe_groups[key]
                if p["tool"] in {"cc1plus", "as"}
            )
            link_peak = max(
                int(p["maxrss_kb"]) for p in probe_groups[key]
                if p["tool"] in {"ld", "collect2"}
            )
            if compile_peak != int(row["compile_peak_kb"]):
                fail(errors, f"compile peak mismatch for {key}")
            if link_peak != int(row["link_peak_kb"]):
                fail(errors, f"link peak mismatch for {key}")
    print(f"CHECK compiler probes: {len(probes)} real subprogram invocations")

    summary = read_csv(root / "summary.csv")
    if len(summary) != len(sizes):
        fail(errors, "summary row count does not match sizes")
    for item in summary:
        n = int(item["n"])
        group = [r for r in runs if int(r["n"]) == n]
        expected = statistics.median(int(r["runtime_peak_kb"]) for r in group)
        if float(item["runtime_peak_median_kb"]) != float(expected):
            fail(errors, f"runtime median mismatch for N={n}")
        if int(item["rounds"]) != len(group):
            fail(errors, f"summary rounds mismatch for N={n}")
    print("CHECK summary: medians and round counts agree with runs.csv")

    for path in root.rglob("*"):
        if path.is_file():
            if path.stat().st_size > 200 * 1024:
                fail(errors, f"file exceeds 200 KiB evidence limit: {path.relative_to(root)}")
            if path.suffix in {".csv", ".log", ".txt", ".json"}:
                text = path.read_text(encoding="utf-8", errors="replace")
                for marker in ("/Users/", "/home/", "C:\\Users\\"):
                    if marker in text:
                        fail(errors, f"absolute user path {marker} in {path.relative_to(root)}")

    if errors:
        for error in errors:
            print(f"FAIL: {error}")
        print(f"VERIFY FAILED: {len(errors)} issue(s)")
        return 1
    print(f"VERIFY ALL-OK: {len(sizes)} sizes, {len(runs)} measured runs, no integrity errors")
    return 0


if __name__ == "__main__":
    sys.exit(main())
