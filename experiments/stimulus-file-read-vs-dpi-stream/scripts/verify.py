#!/usr/bin/env python3
"""Functional, negative-control and saved-result consistency checks."""

import argparse
import csv
import os
from pathlib import Path
import re
import statistics
import subprocess
import tempfile

from benchmark import SUMMARY_RE

MASK32 = 0xffffffff
FNV_OFFSET = 14695981039346656037
FNV_PRIME = 1099511628211
MASK64 = 0xffffffffffffffff


def fnv_update(value, data):
    for byte in data:
        value ^= byte
        value = (value * FNV_PRIME) & MASK64
    return value


def xorshift(state):
    state ^= (state << 13) & MASK32
    state ^= state >> 17
    state ^= (state << 5) & MASK32
    return state & MASK32


def independent_hashes(count, seed):
    state = seed if seed else 0x9e3779b9
    input_hash = FNV_OFFSET
    output_hash = FNV_OFFSET
    for index in range(count):
        state = xorshift(state)
        data = state
        state = xorshift(state)
        payload_a = state
        rotated = ((data << 7) | (data >> 25)) & MASK32
        payload_b = (data ^ rotated ^ ((index * 0x85ebca6b) & MASK32)) & MASK32
        record = index.to_bytes(4, "little") + data.to_bytes(4, "little")
        record += payload_a.to_bytes(4, "little") + payload_b.to_bytes(4, "little")
        input_hash = fnv_update(input_hash, record)
        output_hash = fnv_update(output_hash, index.to_bytes(4, "little") + data.to_bytes(4, "little"))
    return f"{input_hash:016x}", f"{output_hash:016x}"


def read_csv(path):
    with path.open(newline="", encoding="utf-8") as handle:
        return list(csv.DictReader(handle))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--sim", required=True)
    parser.add_argument("--generator", required=True)
    parser.add_argument("--results", default="results")
    parser.add_argument("--seed", type=int, default=20261217)
    parser.add_argument("--pregen-rounds", type=int, default=3)
    parser.add_argument("--functional-only", action="store_true")
    args = parser.parse_args()
    if not 0 <= args.seed <= MASK32:
        parser.error("--seed must fit in uint32")
    if args.pregen_rounds < 1:
        parser.error("--pregen-rounds must be at least 1")

    root = Path(__file__).resolve().parent.parent
    sim = str((root / args.sim).resolve()) if not os.path.isabs(args.sim) else args.sim
    generator = str((root / args.generator).resolve()) if not os.path.isabs(args.generator) else args.generator
    results = (root / args.results).resolve()
    raw = results / "raw"
    raw.mkdir(parents=True, exist_ok=True)

    checks = 0
    failures = []

    def check(name, condition, detail=""):
        nonlocal checks
        checks += 1
        if condition:
            print(f"CHECK {name} PASS")
        else:
            failures.append(f"{name}: {detail}")
            print(f"CHECK {name} FAIL {detail}")

    def run_sim(arguments, cwd, log_name):
        completed = subprocess.run(
            [sim] + arguments,
            cwd=cwd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=60,
            check=False,
        )
        (raw / log_name).write_text(completed.stdout, encoding="utf-8")
        match = SUMMARY_RE.search(completed.stdout)
        return completed.returncode, completed.stdout, match.groupdict() if match else None

    count = 10003
    seed = args.seed
    expected_input, expected_output = independent_hashes(count, seed)

    with tempfile.TemporaryDirectory(prefix="stimulus-verify-") as temp:
        cwd = Path(temp)
        generated = subprocess.run(
            [generator, "stimulus.bin", str(seed), str(count)],
            cwd=cwd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=30,
            check=False,
        )
        (raw / "functional-generation.log").write_text(generated.stdout, encoding="utf-8")
        check("small_file_generation", generated.returncode == 0 and (cwd / "stimulus.bin").stat().st_size == count * 16)

        rc, text, summary = run_sim(
            [f"+MODE=file", "+FILE=stimulus.bin", f"+TXNS={count}", f"+SEED={seed}"],
            cwd,
            "functional-file.log",
        )
        check("file_exit", rc == 0 and summary is not None, text[-500:])
        check(
            "file_independent_hash",
            summary and summary["input_hash"] == expected_input and summary["output_hash"] == expected_output,
            f"got {summary}",
        )
        check("file_counts", summary and summary["txns"] == str(count) and summary["checked"] == str(count)
              and summary["mismatches"] == "0" and summary["status"] == "PASS")

        rc, text, stream_summary = run_sim(
            [f"+MODE=stream", f"+TXNS={count}", f"+SEED={seed}"],
            cwd,
            "functional-stream.log",
        )
        check("stream_exit", rc == 0 and stream_summary is not None, text[-500:])
        check("stream_matches_file", stream_summary and summary
              and stream_summary["input_hash"] == summary["input_hash"]
              and stream_summary["output_hash"] == summary["output_hash"]
              and stream_summary["input_hash"] == expected_input)

        changed_seed = (seed + 1) & MASK32
        rc, text, changed = run_sim(
            [f"+MODE=stream", f"+TXNS={count}", f"+SEED={changed_seed}"],
            cwd,
            "seed-changed.log",
        )
        check("changed_seed_exit", rc == 0 and changed is not None)
        check("changed_seed_hash_differs", changed
              and changed["input_hash"] != expected_input
              and changed["output_hash"] != expected_output)

        stimulus_bytes = (cwd / "stimulus.bin").read_bytes()
        (cwd / "truncated.bin").write_bytes(stimulus_bytes[:-7])
        (cwd / "oversized.bin").write_bytes(stimulus_bytes + b"\0")

        negatives = [
            ("missing", ["+MODE=file", "+FILE=missing.bin", f"+TXNS={count}", f"+SEED={seed}"], "fopen"),
            ("truncated", ["+MODE=file", "+FILE=truncated.bin", f"+TXNS={count}", f"+SEED={seed}"], "file_size"),
            ("oversized", ["+MODE=file", "+FILE=oversized.bin", f"+TXNS={count}", f"+SEED={seed}"], "file_size"),
            ("wrong_count", ["+MODE=file", "+FILE=stimulus.bin", f"+TXNS={count - 1}", f"+SEED={seed}"], "file_size"),
        ]
        for name, arguments, expected_error in negatives:
            rc, text, _ = run_sim(arguments, cwd, f"negative-{name}.log")
            expected_size = (f"actual={len(stimulus_bytes) + 1} expected={len(stimulus_bytes)}"
                             if name == "oversized" else "")
            size_matches = not expected_size or expected_size in text
            check(f"negative_{name}_rejected", rc != 0 and "STIM_ERROR" in text and expected_error in text
                  and size_matches, f"rc={rc}, output={text[-300:]}")

    if not args.functional_only:
        runs = read_csv(results / "runs.csv")
        generations = read_csv(results / "generation.csv")
        summaries = read_csv(results / "summary.csv")
        modes = ("file", "stream")
        by_mode = {mode: [row for row in runs if row["mode"] == mode] for mode in modes}
        rounds = len(by_mode["file"])
        check("five_rounds_each", rounds >= 5 and len(by_mode["stream"]) == rounds,
              f"file={len(by_mode['file'])} stream={len(by_mode['stream'])}")
        print(f"RESULT rounds file={len(by_mode['file'])} stream={len(by_mode['stream'])}")

        for mode, rows in by_mode.items():
            check(f"{mode}_all_exit_zero", all(row["exit_code"] == "0" for row in rows))
            check(f"{mode}_all_pass", all(row["status"] == "PASS" and row["mismatches"] == "0"
                                          and row["txns"] == row["checked"]
                                          and row["seed"] == str(seed) for row in rows))
            hashes = {(row["input_hash"], row["output_hash"]) for row in rows}
            check(f"{mode}_hash_stable", len(hashes) == 1, str(hashes))
            for row in rows:
                log_text = (results / row["log"]).read_text(encoding="utf-8")
                match = SUMMARY_RE.search(log_text)
                check(f"{row['log']}_matches_csv", match is not None
                      and match.group("input_hash") == row["input_hash"]
                      and match.group("output_hash") == row["output_hash"])

        all_hashes = {(row["input_hash"], row["output_hash"]) for row in runs}
        check("full_run_cross_mode_hash", len(all_hashes) == 1, str(all_hashes))
        txns = int(runs[0]["txns"])
        expected_bytes = txns * 16
        check("generation_rounds", len(generations) == args.pregen_rounds
              and all(row["exit_code"] == "0" and row["seed"] == str(seed) for row in generations))
        check("file_bytes_exact", all(int(row["file_bytes"]) == expected_bytes for row in generations),
              f"expected={expected_bytes}")

        for summary in summaries:
            mode = summary["mode"]
            rows = by_mode[mode]
            walls = [float(row["wall_s"]) for row in rows]
            users = [float(row["user_s"]) for row in rows]
            systems = [float(row["system_s"]) for row in rows]
            rss = [int(row["max_rss_kb"]) for row in rows]
            check(f"summary_{mode}_wall_median", summary["wall_median_s"] == f"{statistics.median(walls):.6f}")
            check(f"summary_{mode}_cpu_medians",
                  summary["user_median_s"] == f"{statistics.median(users):.6f}"
                  and summary["system_median_s"] == f"{statistics.median(systems):.6f}")
            check(f"summary_{mode}_rss", int(summary["rss_median_kb"]) == round(statistics.median(rss))
                  and int(summary["rss_max_kb"]) == max(rss))
            check(f"summary_{mode}_counts", int(summary["rounds"]) == len(rows)
                  and int(summary["txns"]) == txns
                  and summary["input_hash"] == rows[0]["input_hash"]
                  and summary["output_hash"] == rows[0]["output_hash"])
            expected_file_bytes = expected_bytes if mode == "file" else 0
            check(f"summary_{mode}_disk", int(summary["file_bytes"]) == expected_file_bytes)

        pregen = statistics.median(float(row["wall_s"]) for row in generations)
        file_summary = next(row for row in summaries if row["mode"] == "file")
        check("pregen_median", file_summary["pregen_wall_median_s"] == f"{pregen:.6f}")
        seed_path = results / "seed.txt"
        check("seed_saved", seed_path.exists() and seed_path.read_text(encoding="utf-8").strip() == str(seed))
        if seed_path.exists():
            print(f"RESULT disk file_bytes={expected_bytes} seed_bytes={seed_path.stat().st_size}")

    if failures:
        print(f"VERIFY FAILED checks={checks} failures={len(failures)}")
        return 1
    print(f"VERIFY ALL-OK checks={checks} failures=0")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
