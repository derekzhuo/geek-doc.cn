#!/usr/bin/env python3
import os
import statistics
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESULTS = ROOT / "results"
RESULTS.mkdir(exist_ok=True)
ROUNDS = int(os.environ.get("ROUNDS", "7"))
CYCLES = int(os.environ.get("CYCLES", "500000"))

COMMANDS = [
    ("icarus", [str(ROOT / "build/icarus/pipe_alu_tb"), "+ENGINE=icarus"]),
    ("verilator", [str(ROOT / "build/verilator/Vpipe_alu_tb"), "+ENGINE=verilator"]),
]

rows = []
for engine, command in COMMANDS:
    for round_id in range(1, ROUNDS + 1):
        started = time.perf_counter_ns()
        completed = subprocess.run(
            command + [f"+CYCLES={CYCLES}"],
            check=True,
            text=True,
            capture_output=True,
        )
        wall_ms = (time.perf_counter_ns() - started) / 1_000_000.0
        result = None
        for line in completed.stdout.splitlines():
            if line.startswith("RESULT "):
                result = {}
                for item in line.split()[1:]:
                    key, value = item.split("=", 1)
                    result[key] = value
                break
        if result is None:
            raise RuntimeError(f"missing RESULT line from {engine}")
        rows.append((engine, round_id, wall_ms, result))

tsv = RESULTS / "bench.tsv"
with tsv.open("w", encoding="ascii") as output:
    output.write("engine round wall_ms cycles checksum valid_count\n")
    for engine, round_id, wall_ms, result in rows:
        output.write(
            f"{engine} {round_id} {wall_ms:.3f} {result['cycles']} "
            f"{result['checksum']} {result['valid_count']}\n"
        )

summary_lines = [
    "engine rounds cycles wall_ms_median wall_ms_min wall_ms_max checksum valid_count"
]
for engine, _ in COMMANDS:
    values = [row[2] for row in rows if row[0] == engine]
    result = next(row[3] for row in rows if row[0] == engine)
    summary_lines.append(
        f"{engine} {ROUNDS} {CYCLES} {statistics.median(values):.3f} "
        f"{min(values):.3f} {max(values):.3f} {result['checksum']} "
        f"{result['valid_count']}"
    )

summary = RESULTS / "bench-summary.txt"
summary.write_text("\n".join(summary_lines) + "\n", encoding="ascii")
print(summary.read_text(), end="")
