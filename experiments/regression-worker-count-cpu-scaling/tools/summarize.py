#!/usr/bin/env python3
import csv
import math
import statistics
import sys
from collections import defaultdict
from pathlib import Path


def read_tsv(path):
    with path.open(newline="", encoding="utf-8") as handle:
        return list(csv.DictReader(handle, delimiter="\t"))


def number(row, key, cast=float):
    return cast(row[key])


def percentile(values, fraction):
    ordered = sorted(values)
    index = max(0, math.ceil(fraction * len(ordered)) - 1)
    return ordered[index]


def write_tsv(path, fieldnames, rows):
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames, delimiter="\t",
                                lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: summarize.py RESULTS_DIR")
    outdir = Path(sys.argv[1])
    raw = outdir / "raw"
    run_paths = sorted(raw.glob("run-*.tsv"))
    if not run_paths:
        raise SystemExit(f"no run TSV files under {raw}")

    runs = []
    tests_by_tag = {}
    for path in run_paths:
        rows = read_tsv(path)
        if len(rows) != 1:
            raise SystemExit(f"expected one run row in {path}")
        run = rows[0]
        tag = run["tag"]
        if tag in tests_by_tag:
            raise SystemExit(f"duplicate run tag: {tag}")
        test_path = raw / f"tests-{tag}.tsv"
        tests = read_tsv(test_path)
        tests_by_tag[tag] = tests
        run["_tests"] = tests
        runs.append(run)

    grouped = defaultdict(list)
    for run in runs:
        grouped[int(run["workers"])].append(run)

    summary_rows = []
    latency_rows = []
    base_throughput = None
    for workers in sorted(grouped):
        group = grouped[workers]
        group.sort(key=lambda row: int(row["round"]))
        makespans = [number(row, "makespan_ms") for row in group]
        throughputs = [number(row, "throughput_tests_s") for row in group]
        cpu_cores = [number(row, "cpu_cores") for row in group]
        rss_peaks = [number(row, "rss_peak_sampled_kib") / 1024.0 for row in group]
        envelopes = [number(row, "rss_slot_envelope_kib") / 1024.0 for row in group]
        throughput = statistics.median(throughputs)
        if workers == 1:
            base_throughput = throughput

        p50_rounds = []
        p95_rounds = []
        max_rounds = []
        for run in group:
            walls = [number(row, "wall_ms") for row in run["_tests"]]
            p50_rounds.append(percentile(walls, 0.50))
            p95_rounds.append(percentile(walls, 0.95))
            max_rounds.append(max(walls))
        p50 = statistics.median(p50_rounds)
        p95 = statistics.median(p95_rounds)

        summary_rows.append({
            "workers": workers,
            "rounds": len(group),
            "makespan_median_ms": f"{statistics.median(makespans):.3f}",
            "makespan_min_ms": f"{min(makespans):.3f}",
            "makespan_max_ms": f"{max(makespans):.3f}",
            "throughput_median_tests_s": f"{throughput:.6f}",
            "throughput_speedup_vs_1": "pending" if base_throughput is None else f"{throughput / base_throughput:.4f}",
            "parallel_efficiency_pct": "pending" if base_throughput is None else f"{100.0 * throughput / (workers * base_throughput):.2f}",
            "cpu_cores_median": f"{statistics.median(cpu_cores):.4f}",
            "rss_peak_sampled_median_mib": f"{statistics.median(rss_peaks):.3f}",
            "rss_slot_envelope_median_mib": f"{statistics.median(envelopes):.3f}",
            "failed_total": sum(number(row, "failed", int) for row in group),
            "signature_mismatch_total": sum(number(row, "signature_mismatch", int) for row in group),
        })
        latency_rows.append({
            "workers": workers,
            "rounds": len(group),
            "test_p50_median_ms": f"{p50:.3f}",
            "test_p95_median_ms": f"{p95:.3f}",
            "test_max_median_ms": f"{statistics.median(max_rounds):.3f}",
            "p95_over_p50": f"{p95 / p50:.3f}" if p50 else "na",
        })

    if base_throughput is None:
        raise SystemExit("worker=1 baseline is required for speedup")
    for row in summary_rows:
        if row["throughput_speedup_vs_1"] == "pending":
            workers = row["workers"]
            throughput = float(row["throughput_median_tests_s"])
            row["throughput_speedup_vs_1"] = f"{throughput / base_throughput:.4f}"
            row["parallel_efficiency_pct"] = f"{100.0 * throughput / (workers * base_throughput):.2f}"

    write_tsv(outdir / "summary.tsv", list(summary_rows[0]), summary_rows)
    write_tsv(outdir / "test-latency.tsv", list(latency_rows[0]), latency_rows)

    run_fields = [key for key in runs[0] if key != "_tests"]
    write_tsv(outdir / "runs.tsv", run_fields,
              [{key: row[key] for key in run_fields} for row in runs])
    test_fields = list(runs[0]["_tests"][0])
    all_tests = [row for run in runs for row in run["_tests"]]
    write_tsv(outdir / "tests.tsv", test_fields, all_tests)

    print("W  R  makespan_ms  tests/s  speedup  p50_ms   p95_ms   cpu_cores  rss_MiB")
    latency_by_workers = {int(row["workers"]): row for row in latency_rows}
    for row in summary_rows:
        workers = int(row["workers"])
        latency = latency_by_workers[workers]
        print(f"{workers:>2}  {row['rounds']:>2}  {float(row['makespan_median_ms']):>11.1f}"
              f"  {float(row['throughput_median_tests_s']):>7.3f}"
              f"  {float(row['throughput_speedup_vs_1']):>7.2f}"
              f"  {float(latency['test_p50_median_ms']):>7.1f}"
              f"  {float(latency['test_p95_median_ms']):>8.1f}"
              f"  {float(row['cpu_cores_median']):>9.2f}"
              f"  {float(row['rss_peak_sampled_median_mib']):>7.1f}")
    print("round_makespan_ms")
    for workers in sorted(grouped):
        values = ",".join(f"{number(row, 'makespan_ms'):.1f}" for row in grouped[workers])
        print(f"  w{workers:02d}: {values}")
    digests = {row["digest"] for row in runs}
    print(f"runs={len(runs)} tests={sum(len(row['_tests']) for row in runs)} "
          f"unique_digests={len(digests)} "
          f"failed={sum(number(row, 'failed', int) for row in runs)} "
          f"signature_mismatch={sum(number(row, 'signature_mismatch', int) for row in runs)}")


if __name__ == "__main__":
    main()
