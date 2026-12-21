#!/usr/bin/env python3
"""Run the dynamic-array fault matrix and matched workload timing."""

from __future__ import annotations

import argparse
import csv
import os
import re
import statistics
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESULTS = ROOT / "results"
DETECTION_DIR = RESULTS / "detection"
NATIVE = "./build/array_native"
ASAN = "./build/array_asan"

VALGRIND = [
    "valgrind",
    "--tool=memcheck",
    "--leak-check=full",
    "--show-leak-kinds=definite,possible",
    "--errors-for-leak-kinds=definite,possible",
    "--error-exitcode=99",
    "--num-callers=16",
]

EXPECTED = {
    "asan": {
        "overflow": "heap-buffer-overflow",
        "uaf": "heap-use-after-free",
        "leak": "Direct leak of",
    },
    "valgrind": {
        "overflow": "Invalid write of size",
        "uaf": "Invalid read of size",
        # Stale pointers in drained stack frames can make Memcheck classify
        # a lost heap block as "possibly lost" rather than "definitely lost".
        "leak": ("definitely lost:", "possibly lost:"),
    },
}


def environment(tool: str) -> dict[str, str]:
    env = os.environ.copy()
    if tool == "asan":
        env["ASAN_OPTIONS"] = (
            "detect_leaks=1:halt_on_error=1:abort_on_error=0:"
            "strict_string_checks=1"
        )
    return env


def run_command(command: list[str], tool: str) -> tuple[int, str, int]:
    started = time.perf_counter_ns()
    proc = subprocess.run(
        command,
        cwd=ROOT,
        env=environment(tool),
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        errors="replace",
        timeout=180,
    )
    wall_ns = time.perf_counter_ns() - started
    return proc.returncode, proc.stdout, wall_ns


def source_sites(output: str) -> str:
    sites = []
    for match in re.findall(r"(?:src/)?(?:faults|array|main)\.c:\d+", output):
        if match not in sites:
            sites.append(match)
    return ";".join(sites[:6])


def detection_round(n: int) -> list[dict[str, object]]:
    DETECTION_DIR.mkdir(parents=True, exist_ok=True)
    rows: list[dict[str, object]] = []
    for fault in (
        "none",
        "overflow",
        "uaf",
        "leak",
        "fixed-overflow",
        "fixed-uaf",
        "fixed-leak",
    ):
        for tool in ("native", "asan", "valgrind"):
            if tool == "native":
                command = [NATIVE, "fault", str(n), fault]
                expected_markers = ()
            elif tool == "asan":
                command = [ASAN, "fault", str(n), fault]
                marker = EXPECTED[tool].get(fault, "")
                expected_markers = (marker,) if marker else ()
            else:
                command = VALGRIND + [
                    "--track-origins=yes",
                    NATIVE,
                    "fault",
                    str(n),
                    fault,
                ]
                marker = EXPECTED[tool].get(fault, "")
                if isinstance(marker, tuple):
                    expected_markers = marker
                else:
                    expected_markers = (marker,) if marker else ()

            rc, output, wall_ns = run_command(command, tool)
            log_name = f"{tool}_{fault}.log"
            (DETECTION_DIR / log_name).write_text(output, encoding="utf-8")
            detected = any(marker in output for marker in expected_markers)
            if fault == "none" or fault.startswith("fixed-"):
                ok = rc == 0 and "ERROR: AddressSanitizer" not in output
                if tool == "valgrind":
                    ok = ok and "ERROR SUMMARY: 0 errors" in output
            elif tool == "native":
                ok = True  # Baseline only: no detection capability is assumed.
            else:
                ok = detected and rc != 0

            first_line = ""
            for line in output.splitlines():
                if not any(marker in line for marker in expected_markers):
                    continue
                if re.search(r"(?:definitely|possibly) lost:\s+0 bytes", line):
                    continue
                first_line = line.strip()
                break
            row = {
                "fault": fault,
                "tool": tool,
                "n": n,
                "returncode": rc,
                "detected": "yes" if detected else "no",
                "expected_marker": "|".join(expected_markers),
                "ok": "yes" if ok else "no",
                "wall_ms": f"{wall_ns / 1e6:.3f}",
                "source_sites": source_sites(output),
                "report_lines": len(output.splitlines()),
                "log": f"results/detection/{log_name}",
                "first_report": first_line[:240],
            }
            rows.append(row)
            print(f"\n===== DETECT {tool} fault={fault} rc={rc} =====")
            print("COMMAND:", " ".join(command))
            print(output.rstrip())
            print(
                f"DETECT_SUMMARY tool={tool} fault={fault} rc={rc} "
                f"detected={row['detected']} ok={row['ok']} "
                f"wall_ms={row['wall_ms']} sites={row['source_sites'] or '-'}"
            )
            if not ok:
                raise RuntimeError(f"detection matrix failed: {tool}/{fault}")

    with (RESULTS / "detection.csv").open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    return rows


def parse_bench(output: str) -> tuple[int, str, int, int]:
    match = re.search(
        r"BENCH n=(\d+) elapsed_ns=(\d+) checksum=([0-9a-f]+) "
        r"len=(\d+) cap=(\d+)",
        output,
    )
    if not match:
        raise RuntimeError(f"BENCH line missing:\n{output}")
    return int(match.group(2)), match.group(3), int(match.group(4)), int(match.group(5))


def benchmark_rounds(n: int, rounds: int) -> list[dict[str, object]]:
    commands = {
        "native": [NATIVE, "bench", str(n)],
        "asan": [ASAN, "bench", str(n)],
        "valgrind": VALGRIND + ["--quiet", NATIVE, "bench", str(n)],
    }

    for tool, command in commands.items():
        rc, output, _ = run_command(command, tool)
        if rc != 0:
            raise RuntimeError(f"warmup failed: {tool} rc={rc}\n{output}")
        elapsed, checksum, length, capacity = parse_bench(output)
        print(
            f"WARMUP tool={tool} n={n} elapsed_ns={elapsed} "
            f"checksum={checksum} len={length} cap={capacity}"
        )

    rows: list[dict[str, object]] = []
    expected_checksum = None
    for round_index in range(1, rounds + 1):
        for tool, command in commands.items():
            rc, output, wall_ns = run_command(command, tool)
            if rc != 0:
                raise RuntimeError(f"benchmark failed: {tool} rc={rc}\n{output}")
            elapsed, checksum, length, capacity = parse_bench(output)
            if expected_checksum is None:
                expected_checksum = checksum
            if checksum != expected_checksum:
                raise RuntimeError(f"checksum mismatch: {tool} {checksum}")
            row = {
                "tool": tool,
                "round": round_index,
                "n": n,
                "elapsed_ns": elapsed,
                "wall_ns": wall_ns,
                "checksum": checksum,
                "length": length,
                "capacity": capacity,
            }
            rows.append(row)
            print(
                f"BENCH_ROUND tool={tool} round={round_index} n={n} "
                f"elapsed_ns={elapsed} wall_ms={wall_ns / 1e6:.3f} "
                f"checksum={checksum} cap={capacity}"
            )

    with (RESULTS / "benchmark.csv").open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)

    summary = []
    native_median = statistics.median(
        int(r["elapsed_ns"]) for r in rows if r["tool"] == "native"
    )
    native_wall_median = statistics.median(
        int(r["wall_ns"]) for r in rows if r["tool"] == "native"
    )
    for tool in ("native", "asan", "valgrind"):
        selected = [r for r in rows if r["tool"] == tool]
        values = [int(r["elapsed_ns"]) for r in selected]
        walls = [int(r["wall_ns"]) for r in selected]
        median = statistics.median(values)
        wall_median = statistics.median(walls)
        summary.append(
            {
                "tool": tool,
                "n": n,
                "rounds": rounds,
                "median_elapsed_ns": f"{median:.0f}",
                "min_elapsed_ns": min(values),
                "max_elapsed_ns": max(values),
                "median_ns_per_op": f"{median / (2 * n):.3f}",
                "workload_ratio": f"{median / native_median:.3f}",
                "median_wall_ms": f"{wall_median / 1e6:.3f}",
                "wall_ratio": f"{wall_median / native_wall_median:.3f}",
                "checksum": selected[0]["checksum"],
            }
        )

    with (RESULTS / "summary.csv").open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=list(summary[0]))
        writer.writeheader()
        writer.writerows(summary)

    print("\n===== PERF_SUMMARY =====")
    for row in summary:
        print(
            f"PERF tool={row['tool']} n={n} rounds={rounds} "
            f"workload_slowdown={row['workload_ratio']}x "
            f"wall_slowdown={row['wall_ratio']}x "
            f"median_workload_ns={row['median_elapsed_ns']} "
            f"range_ns={row['min_elapsed_ns']}-{row['max_elapsed_ns']} "
            f"ns_per_push_get={row['median_ns_per_op']} "
            f"median_wall_ms={row['median_wall_ms']} "
            f"checksum={row['checksum']}"
        )
    return rows


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--n", type=int, default=2_000_000)
    parser.add_argument("--rounds", type=int, default=7)
    parser.add_argument("--skip-detection", action="store_true")
    parser.add_argument("--skip-benchmark", action="store_true")
    args = parser.parse_args()
    if not (1 <= args.n <= 5_000_000):
        parser.error("--n must be in 1..5000000")
    if args.rounds < 5:
        parser.error("--rounds must be >= 5")

    RESULTS.mkdir(exist_ok=True)
    if not args.skip_detection:
        detection_round(args.n)
    if not args.skip_benchmark:
        benchmark_rounds(args.n, args.rounds)
    print("ALL_EXPERIMENT_CHECKS_PASSED")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except subprocess.TimeoutExpired as exc:
        print(f"TIMEOUT: {exc.cmd}", file=sys.stderr)
        sys.exit(124)
