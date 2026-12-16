#!/usr/bin/env python3
"""Run isolated full-retention and filtered-retention query processes."""

import argparse
import csv
import datetime as dt
import hashlib
import json
import math
import statistics
import subprocess
import sys
import time
from pathlib import Path

MODES = ("full", "stream")
RUN_FIELDS = [
    "round", "qid", "mode", "order", "signal", "start_ns", "end_ns",
    "count", "hash", "first_ts", "last_ts", "scanned", "retained",
    "sizeof_event", "parse_ms", "query_ms", "wall_ms", "process_wall_ms",
    "vmhwm_kb",
]


def read_header(path: Path) -> dict:
    with path.open("r", encoding="ascii") as handle:
        line = handle.readline().strip()
    parts = line.split()
    if not parts or parts[0] != "WSTREAM1":
        raise ValueError(f"unsupported waveform header: {line!r}")
    values = {}
    for token in parts[1:]:
        key, value = token.split("=", 1)
        values[key] = int(value)
    if not 0 < values["events"] <= values["signals"] * values["ticks"]:
        raise ValueError("header event count is outside the declared signal grid")
    return values


def query_plan(header: dict) -> list[dict]:
    ticks = header["ticks"]
    dt_ns = header["dt_ns"]
    if ticks < 20:
        raise ValueError("the main matrix requires at least 20 ticks")
    start_tick = ticks * 2 // 5
    width = max(1, ticks // 20)
    end_tick = start_tick + width - 1
    if end_tick >= ticks:
        raise ValueError("window falls outside the generated trace")
    last_ts = (ticks - 1) * dt_ns
    target = 17 if header["signals"] > 17 else 0
    window_start = start_tick * dt_ns
    window_end = end_tick * dt_ns
    return [
        {
            "qid": "window-5pct", "signal": target,
            "start_ns": window_start, "end_ns": window_end,
            "meaning": "5% of ticks, exact first and last timestamps",
        },
        {
            "qid": "full-history", "signal": target,
            "start_ns": 0, "end_ns": last_ts,
            "meaning": "same signal over the complete trace",
        },
        {
            "qid": "missing-signal", "signal": max(999, header["signals"]),
            "start_ns": window_start, "end_ns": window_end,
            "meaning": "signal absent from the file",
        },
        {
            "qid": "empty-gap", "signal": target,
            "start_ns": window_start + 1, "end_ns": window_start + dt_ns - 1,
            "meaning": "valid ordered interval between two recorded timestamps",
        },
    ]


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(4 * 1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def parse_output(stdout: str) -> dict:
    parsed = {}
    for line in stdout.splitlines():
        prefix = next((name for name in ("RESULT", "SCAN", "TIME", "MEM")
                       if line.startswith(name + " ")), None)
        if not prefix:
            continue
        for token in line[len(prefix) + 1:].split():
            key, value = token.split("=", 1)
            if key not in ("q", "mode"):
                parsed[key] = value
    required = {
        "count", "hash", "first_ts", "last_ts", "events", "retained",
        "sizeof_event", "parse_ms", "query_ms", "wall_ms",
        "vmhwm_kb",
    }
    missing = required - parsed.keys()
    if missing:
        raise ValueError(f"missing output fields {sorted(missing)} in:\n{stdout}")
    parsed["scanned"] = parsed.pop("events")
    return parsed


def run_process(binary: Path, file: Path, query: dict, mode: str) -> tuple[dict, str, float]:
    command = [
        str(binary), "query", "--file", str(file), "--mode", mode,
        "--label", query["qid"], "--signal", str(query["signal"]),
        "--start", str(query["start_ns"]), "--end", str(query["end_ns"]),
    ]
    before = time.perf_counter()
    completed = subprocess.run(command, text=True, capture_output=True, check=False)
    elapsed_ms = (time.perf_counter() - before) * 1000.0
    if completed.returncode != 0:
        raise RuntimeError(
            f"query failed rc={completed.returncode}: {command}\n"
            f"stdout={completed.stdout}\nstderr={completed.stderr}"
        )
    output = completed.stdout + (("\nSTDERR:\n" + completed.stderr)
                                 if completed.stderr else "")
    return parse_output(completed.stdout), output, elapsed_ms


def summarize(rows: list[dict]) -> list[dict]:
    groups = {}
    for row in rows:
        groups.setdefault((row["qid"], row["mode"]), []).append(row)
    summary = []
    for (qid, mode), items in groups.items():
        def values(key):
            return [float(item[key]) for item in items]

        def stat_block(key, digits=3):
            nums = values(key)
            return {
                f"{key}_median": f"{statistics.median(nums):.{digits}f}",
                f"{key}_min": f"{min(nums):.{digits}f}",
                f"{key}_max": f"{max(nums):.{digits}f}",
            }

        first = items[0]
        entry = {
            "qid": qid, "mode": mode, "n": str(len(items)),
            "count": first["count"], "retained": first["retained"],
        }
        entry.update(stat_block("wall_ms"))
        entry.update(stat_block("parse_ms"))
        entry.update(stat_block("query_ms"))
        entry.update(stat_block("process_wall_ms"))
        entry.update(stat_block("vmhwm_kb", 1))
        summary.append(entry)
    return summary


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--binary", required=True, type=Path)
    parser.add_argument("--file", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--rounds", type=int, default=5)
    args = parser.parse_args()
    if args.rounds < 3:
        parser.error("--rounds must be at least 3")
    if args.out.exists() and any(args.out.iterdir()):
        parser.error(f"output directory is not empty: {args.out}")
    args.out.mkdir(parents=True, exist_ok=True)

    header = read_header(args.file)
    queries = query_plan(header)
    size_before = args.file.stat().st_size
    sha_before = sha256_file(args.file)
    print(f"FILE bytes={size_before} events={header['events']} "
          f"signals={header['signals']} ticks={header['ticks']} "
          f"dt_ns={header['dt_ns']} sha256={sha_before}")

    raw_log = []
    # Two complete scans warm the same file before measured processes start.
    for mode in MODES:
        _, output, _ = run_process(args.binary, args.file, queries[0], mode)
        raw_log.append(f"WARMUP q={queries[0]['qid']} mode={mode}\n{output}")

    rows = []
    order = 0
    for round_no in range(1, args.rounds + 1):
        for query in queries:
            modes = MODES if (round_no + queries.index(query)) % 2 else tuple(reversed(MODES))
            for mode in modes:
                order += 1
                parsed, output, process_wall_ms = run_process(
                    args.binary, args.file, query, mode)
                raw_log.append(
                    f"RUN round={round_no} order={order} q={query['qid']} mode={mode}\n"
                    + output
                )
                row = {
                    "round": round_no, "qid": query["qid"], "mode": mode,
                    "order": order, "signal": query["signal"],
                    "start_ns": query["start_ns"], "end_ns": query["end_ns"],
                    "process_wall_ms": f"{process_wall_ms:.3f}",
                }
                row.update(parsed)
                rows.append(row)

    canonical = {}
    for row in rows:
        signature = (row["count"], row["hash"], row["first_ts"], row["last_ts"])
        previous = canonical.setdefault(row["qid"], signature)
        if previous != signature:
            raise RuntimeError(f"non-deterministic result for {row['qid']}: "
                               f"{previous} != {signature}")

    queries_rows = []
    for query in queries:
        signatures = {
            (row["count"], row["hash"], row["first_ts"], row["last_ts"])
            for row in rows if row["qid"] == query["qid"]
        }
        if len(signatures) != 1:
            raise RuntimeError(f"modes disagree for {query['qid']}: {signatures}")
        count, digest, first_ts, last_ts = next(iter(signatures))
        queries_rows.append({
            **query, "count": count, "hash": digest,
            "first_ts": first_ts, "last_ts": last_ts,
            "modes_match": "yes",
        })
        print(f"QUERY q={query['qid']} signal={query['signal']} "
              f"window=[{query['start_ns']},{query['end_ns']}] "
              f"count={count} first_ts={first_ts} last_ts={last_ts} "
              f"hash={digest} modes_match=yes")

    with (args.out / "runs.csv").open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=RUN_FIELDS)
        writer.writeheader()
        for row in rows:
            writer.writerow({key: row[key] for key in RUN_FIELDS})
    query_fields = ["qid", "signal", "start_ns", "end_ns", "meaning",
                    "count", "hash", "first_ts", "last_ts", "modes_match"]
    with (args.out / "queries.csv").open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=query_fields)
        writer.writeheader()
        writer.writerows(queries_rows)

    summary = summarize(rows)
    summary_fields = list(summary[0].keys())
    with (args.out / "summary.csv").open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=summary_fields)
        writer.writeheader()
        writer.writerows(summary)

    sha_after = sha256_file(args.file)
    metadata = {
        "created_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "python": sys.version.split()[0],
        "platform": sys.platform,
        "rounds": args.rounds,
        "runs": len(rows),
        "cache_state": "warm page cache; no cold-cache claim",
        "measurement": {
            "wall_ms": "inside process, before fopen through query completion",
            "process_wall_ms": "Python perf_counter around subprocess",
            "vmhwm_kb": "/proc/self/status VmHWM while retained events are alive",
        },
        "file": {
            "bytes": size_before, "sha256_before": sha_before,
            "sha256_after": sha_after, **header,
            "target_event_fraction": 1.0 / header["signals"],
        },
    }
    (args.out / "metadata.json").write_text(
        json.dumps(metadata, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    (args.out / "process-output.log").write_text(
        "\n".join(raw_log), encoding="utf-8")

    for entry in summary:
        print(f"SUMMARY q={entry['qid']} mode={entry['mode']} n={entry['n']} "
              f"wall_ms_median={entry['wall_ms_median']} "
              f"range=[{entry['wall_ms_min']},{entry['wall_ms_max']}] "
              f"vmhwm_kb_median={entry['vmhwm_kb_median']} "
              f"range=[{entry['vmhwm_kb_min']},{entry['vmhwm_kb_max']}] "
              f"retained={entry['retained']}")
    print(f"MATRIX-ALL-OK queries={len(queries)} rounds={args.rounds} "
          f"runs={len(rows)} file_unchanged={sha_before == sha_after}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
