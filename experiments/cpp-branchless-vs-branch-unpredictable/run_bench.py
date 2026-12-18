#!/usr/bin/env python3
import csv
import json
import os
import select
import statistics
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "results"
RAW = OUT / "perf-csv"
ROUNDS = int(os.environ.get("ROUNDS", "7"))
COUNT = int(os.environ.get("N", "67108864"))
PERF = os.environ.get("PERF", "perf")
PATTERNS = ("random", "sorted", "all-true")
EVENTS = ("cycles", "instructions", "branches", "branch-misses")


def readline_with_timeout(stream, timeout=90):
    ready, _, _ = select.select([stream], [], [], timeout)
    if not ready:
        raise TimeoutError("timed out waiting for benchmark output")
    return stream.readline().strip()


def parse_perf(path):
    values = {}
    for line in path.read_text().splitlines():
        if not line or line.startswith("#"):
            continue
        fields = line.split(",")
        if len(fields) < 3:
            continue
        raw, event = fields[0], fields[2]
        if event not in EVENTS:
            continue
        if raw in ("<not supported>", "<not counted>") or not raw:
            raise RuntimeError(f"unsupported event {event}: {raw}")
        values[event] = int(float(raw))
    missing = set(EVENTS) - set(values)
    if missing:
        raise RuntimeError(f"missing perf events: {sorted(missing)}")
    return values


def one_run(implementation, pattern, round_index):
    stem = f"{pattern}-{implementation}-r{round_index}"
    stderr_path = RAW / f"{stem}.bench.stderr"
    with stderr_path.open("w") as stderr:
        command = [str(ROOT / "bin" / "bench"), implementation, pattern, str(COUNT)]
        if subprocess.run(["sh", "-c", "command -v taskset >/dev/null 2>&1"]).returncode == 0:
            command = ["taskset", "-c", "0", *command]
        bench = subprocess.Popen(
            command,
            cwd=ROOT,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=stderr,
            text=True,
            bufsize=1,
        )
        try:
            ready = readline_with_timeout(bench.stdout)
            if not ready.startswith("READY "):
                raise RuntimeError(f"unexpected benchmark readiness line: {ready}")
            pid = int(ready.split()[1])
            perf_path = RAW / f"{stem}.perf.csv"
            perf_err = RAW / f"{stem}.perf.stderr"
            with perf_err.open("w") as perf_stderr:
                perf = subprocess.Popen(
                    [PERF, "stat", "-e", ",".join(EVENTS), "-x,", "-o", str(perf_path), "-p", str(pid)],
                    stdout=subprocess.DEVNULL,
                    stderr=perf_stderr,
                )
                time.sleep(0.20)
                if perf.poll() is not None:
                    raise RuntimeError(f"perf exited before measurement for {stem}")
                bench.stdin.write("run\n")
                bench.stdin.flush()
                result = readline_with_timeout(bench.stdout)
                bench.wait(timeout=30)
                perf.wait(timeout=30)
            if bench.returncode != 0 or perf.returncode != 0:
                raise RuntimeError(f"nonzero exit for {stem}: bench={bench.returncode} perf={perf.returncode}")
            fields = result.split()
            if len(fields) != 6 or fields[0] != "RESULT":
                raise RuntimeError(f"unexpected result line: {result}")
            elapsed_ns = int(fields[4])
            checksum = int(fields[5])
            events = parse_perf(perf_path)
            return {
                "implementation": implementation,
                "pattern": pattern,
                "round": round_index,
                "count": COUNT,
                "elapsed_ms": elapsed_ns / 1e6,
                "checksum": checksum,
                **events,
                "branch_miss_pct": 100.0 * events["branch-misses"] / events["branches"],
            }
        finally:
            if bench.poll() is None:
                bench.kill()
            if "perf" in locals() and perf.poll() is None:
                perf.kill()


def summarize(samples):
    groups = {}
    for sample in samples:
        key = (sample["pattern"], sample["implementation"])
        groups.setdefault(key, []).append(sample)
    summary = []
    for pattern in PATTERNS:
        for implementation in ("if", "branchless"):
            rows = groups[(pattern, implementation)]
            item = {"pattern": pattern, "implementation": implementation, "n": len(rows)}
            for metric in ("elapsed_ms", "branches", "branch-misses", "branch_miss_pct", "cycles", "instructions"):
                values = [row[metric] for row in rows]
                quartiles = statistics.quantiles(values, n=4, method="inclusive") if len(values) >= 4 else [min(values), statistics.median(values), max(values)]
                item[metric] = {
                    "median": statistics.median(values),
                    "min": min(values),
                    "max": max(values),
                    "q1": quartiles[0],
                    "q3": quartiles[2],
                    "samples": values,
                }
            summary.append(item)
    return summary


def main():
    OUT.mkdir(exist_ok=True)
    RAW.mkdir(exist_ok=True)
    samples = []
    with (OUT / "results.jsonl").open("w") as jsonl:
        for round_index in range(1, ROUNDS + 1):
            implementations = ("if", "branchless") if round_index % 2 else ("branchless", "if")
            for pattern in PATTERNS:
                for implementation in implementations:
                    row = one_run(implementation, pattern, round_index)
                    samples.append(row)
                    jsonl.write(json.dumps(row, ensure_ascii=False) + "\n")
                    jsonl.flush()
                    print(
                        f"round={round_index} pattern={pattern:8s} impl={implementation:10s} "
                        f"time_ms={row['elapsed_ms']:.3f} branches={row['branches']} "
                        f"branch_misses={row['branch-misses']} miss_pct={row['branch_miss_pct']:.4f} "
                        f"checksum={row['checksum']}",
                        flush=True,
                    )

    checksums = {}
    for row in samples:
        checksums.setdefault(row["pattern"], set()).add(row["checksum"])
    for pattern, values in checksums.items():
        if len(values) != 1:
            raise RuntimeError(f"checksum mismatch for {pattern}: {values}")

    summary = summarize(samples)
    (OUT / "summary.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n")
    with (OUT / "summary.csv").open("w", newline="") as handle:
        fields = ["pattern", "implementation", "n"]
        for metric in ("elapsed_ms", "branch-misses", "branch_miss_pct", "cycles", "instructions"):
            fields.extend(f"{metric}_{stat}" for stat in ("median", "min", "max", "q1", "q3"))
        writer = csv.DictWriter(handle, fieldnames=fields)
        writer.writeheader()
        for item in summary:
            row = {"pattern": item["pattern"], "implementation": item["implementation"], "n": item["n"]}
            for metric in ("elapsed_ms", "branch-misses", "branch_miss_pct", "cycles", "instructions"):
                for stat in ("median", "min", "max", "q1", "q3"):
                    row[f"{metric}_{stat}"] = item[metric][stat]
            writer.writerow(row)

    with (OUT / "results.txt").open("w") as handle:
        for item in summary:
            t = item["elapsed_ms"]
            m = item["branch-misses"]
            p = item["branch_miss_pct"]
            line = (
                f"{item['pattern']:8s} {item['implementation']:10s} "
                f"time_median_ms={t['median']:.3f} range=[{t['min']:.3f}, {t['max']:.3f}] "
                f"IQR=[{t['q1']:.3f}, {t['q3']:.3f}] "
                f"branch_misses_median={m['median']:.0f} range=[{m['min']:.0f}, {m['max']:.0f}] "
                f"miss_pct_median={p['median']:.4f} checksum_consistent=yes"
            )
            print(line)
            handle.write(line + "\n")
        handle.write("\nAll timing samples (ms):\n")
        for item in summary:
            values = ", ".join(f"{value:.3f}" for value in item["elapsed_ms"]["samples"])
            handle.write(f"{item['pattern']} {item['implementation']}: {values}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
