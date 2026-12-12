#!/usr/bin/env python3
import os
import re
import statistics
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESULTS = ROOT / "results"
WAVES = ROOT / "waves"
CYCLES = 300_000
ROUNDS = 7
MODES = ("notrace", "vcd", "fst")
SIG_RE = re.compile(r"signature=(0x[0-9a-f]+)")


def run_one(mode: str, round_id: int):
    wave = WAVES / f"trace.{mode}"
    if wave.exists():
        wave.unlink()

    cmd = [f"./sim-{mode}", "--cycles", str(CYCLES)]
    if mode != "notrace":
        cmd.extend(["--trace", str(wave)])

    started = time.perf_counter_ns()
    proc = subprocess.run(cmd, cwd=ROOT, text=True, capture_output=True, check=True)
    wall_ms = (time.perf_counter_ns() - started) / 1_000_000
    match = SIG_RE.search(proc.stdout)
    if not match:
        raise RuntimeError(f"missing signature in {mode} round {round_id}")
    signature = match.group(1)
    size = wave.stat().st_size if wave.exists() else 0

    with (RESULTS / f"run-{mode}.log").open("a", encoding="utf-8") as log:
        log.write(f"$ {' '.join(cmd)}\n")
        log.write(proc.stdout)
        if proc.stderr:
            log.write(proc.stderr)
        log.write(f"wall_ms={wall_ms:.3f} bytes={size}\n")

    return mode, round_id, wall_ms, CYCLES, signature, size


def main():
    RESULTS.mkdir(exist_ok=True)
    WAVES.mkdir(exist_ok=True)
    for mode in MODES:
        (RESULTS / f"run-{mode}.log").write_text("", encoding="utf-8")

    rows = []
    for mode in MODES:
        for round_id in range(1, ROUNDS + 1):
            rows.append(run_one(mode, round_id))

    tsv = RESULTS / "bench.tsv"
    with tsv.open("w", encoding="utf-8") as f:
        f.write("mode round wall_ms cycles signature bytes\n")
        for row in rows:
            f.write(f"{row[0]} {row[1]} {row[2]:.3f} {row[3]} {row[4]} {row[5]}\n")

    signatures = {row[4] for row in rows}
    if len(signatures) != 1:
        raise RuntimeError(f"signature mismatch: {signatures}")

    lines = [
        "mode rounds cycles wall_ms_median wall_ms_min wall_ms_max final_bytes signature",
    ]
    for mode in MODES:
        values = [row[2] for row in rows if row[0] == mode]
        final_bytes = next(row[5] for row in rows if row[0] == mode and row[1] == ROUNDS)
        signature = next(row[4] for row in rows if row[0] == mode)
        lines.append(
            f"{mode} {ROUNDS} {CYCLES} {statistics.median(values):.3f} "
            f"{min(values):.3f} {max(values):.3f} {final_bytes} {signature}"
        )

    (RESULTS / "bench-summary.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))
    print()
    print("per-round measurements")
    for row in rows:
        print(f"{row[0]} round={row[1]} wall_ms={row[2]:.3f} bytes={row[5]} signature={row[4]}")


if __name__ == "__main__":
    main()
