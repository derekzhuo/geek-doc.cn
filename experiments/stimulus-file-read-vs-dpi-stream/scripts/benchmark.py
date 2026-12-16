#!/usr/bin/env python3
"""Run paired file/stream simulations and collect per-child wait4 rusage."""

import argparse
import csv
import os
from pathlib import Path
import re
import shutil
import statistics
import tempfile
import time

SUMMARY_RE = re.compile(
    r"STIM_SUMMARY mode=(?P<mode>\w+) seed=(?P<seed>\d+) txns=(?P<txns>\d+) "
    r"checked=(?P<checked>\d+) mismatches=(?P<mismatches>\d+) "
    r"input_hash=(?P<input_hash>[0-9a-f]+) output_hash=(?P<output_hash>[0-9a-f]+) "
    r"status=(?P<status>\w+)"
)
GEN_RE = re.compile(
    r"GENERATE seed=(?P<seed>\d+) records=(?P<records>\d+) "
    r"record_bytes=(?P<record_bytes>\d+) file_bytes=(?P<file_bytes>\d+)"
)


def execute(command, log_path, cwd):
    log_path.parent.mkdir(parents=True, exist_ok=True)
    started = time.monotonic()
    pid = os.fork()
    if pid == 0:
        fd = os.open(log_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
        os.dup2(fd, 1)
        os.dup2(fd, 2)
        os.close(fd)
        os.chdir(cwd)
        try:
            os.execv(command[0], command)
        except OSError:
            os._exit(127)

    _, status, rusage = os.wait4(pid, 0)
    wall = time.monotonic() - started
    exit_code = os.waitstatus_to_exitcode(status)
    # Linux wait4 reports ru_maxrss in KiB; macOS reports bytes.
    rss_kb = rusage.ru_maxrss if os.uname().sysname == "Linux" else rusage.ru_maxrss / 1024
    text = log_path.read_text(encoding="utf-8", errors="replace")
    return {
        "exit_code": exit_code,
        "wall_s": wall,
        "user_s": rusage.ru_utime,
        "system_s": rusage.ru_stime,
        "max_rss_kb": int(rss_kb),
        "text": text,
    }


def parse_summary(text):
    match = SUMMARY_RE.search(text)
    if not match:
        raise RuntimeError(f"missing STIM_SUMMARY in log:\n{text[-2000:]}")
    return match.groupdict()


def write_csv(path, rows, fields):
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields)
        writer.writeheader()
        for row in rows:
            writer.writerow({key: row[key] for key in fields})


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--sim", required=True)
    parser.add_argument("--generator", required=True)
    parser.add_argument("--results", required=True)
    parser.add_argument("--txns", type=int, default=8_388_608)
    parser.add_argument("--seed", type=int, default=20261217)
    parser.add_argument("--rounds", type=int, default=5)
    parser.add_argument("--pregen-rounds", type=int, default=3)
    args = parser.parse_args()

    if args.rounds < 5:
        parser.error("--rounds must be at least 5")
    if args.pregen_rounds < 1:
        parser.error("--pregen-rounds must be at least 1")
    if args.txns <= 0 or args.txns > 0xffffffff:
        parser.error("txns must fit in uint32")
    if not 0 <= args.seed <= 0xffffffff:
        parser.error("--seed must fit in uint32")

    root = Path(__file__).resolve().parent.parent
    sim = str((root / args.sim).resolve()) if not os.path.isabs(args.sim) else args.sim
    generator = str((root / args.generator).resolve()) if not os.path.isabs(args.generator) else args.generator
    results = (root / args.results).resolve()
    raw = results / "raw"
    raw.mkdir(parents=True, exist_ok=True)

    work = Path(tempfile.mkdtemp(prefix="stimulus-bench-"))
    try:
        stimulus_path = work / "stimulus.bin"
        generation_rows = []
        for round_no in range(1, args.pregen_rounds + 1):
            log = raw / f"generation-r{round_no}.log"
            measured = execute(
                [generator, str(stimulus_path), str(args.seed), str(args.txns)],
                log,
                work,
            )
            match = GEN_RE.search(measured["text"])
            if measured["exit_code"] != 0 or not match:
                raise RuntimeError(f"generation round {round_no} failed")
            row = {
                "round": round_no,
                "seed": match.group("seed"),
                **{key: measured[key] for key in ("exit_code", "wall_s", "user_s", "system_s", "max_rss_kb")},
                "records": int(match.group("records")),
                "file_bytes": stimulus_path.stat().st_size,
                "log": str(log.relative_to(results)),
            }
            generation_rows.append(row)
            print(
                f"PREGEN r{round_no} wall={row['wall_s']:.6f}s "
                f"rss={row['max_rss_kb']}KB bytes={row['file_bytes']}"
            )

        common = [f"+TXNS={args.txns}", f"+SEED={args.seed}"]
        # One unmeasured run per mode warms both the file and executable paths.
        for mode in ("file", "stream"):
            command = [sim, f"+MODE={mode}"] + common
            if mode == "file":
                command.append("+FILE=stimulus.bin")
            warm = execute(command, raw / f"warm-{mode}.log", work)
            summary = parse_summary(warm["text"])
            if warm["exit_code"] != 0 or summary["status"] != "PASS":
                raise RuntimeError(f"{mode} warm-up failed")

        run_rows = []
        expected_hashes = {}
        for round_no in range(1, args.rounds + 1):
            modes = ("file", "stream") if round_no % 2 else ("stream", "file")
            for mode in modes:
                log_name = f"{mode}-r{round_no}.log"
                command = [sim, f"+MODE={mode}"] + common
                if mode == "file":
                    command.append("+FILE=stimulus.bin")
                measured = execute(command, raw / log_name, work)
                summary = parse_summary(measured["text"])
                if measured["exit_code"] != 0 or summary["status"] != "PASS":
                    raise RuntimeError(f"{mode} round {round_no} failed")
                if int(summary["txns"]) != args.txns or int(summary["checked"]) != args.txns:
                    raise RuntimeError(f"{mode} round {round_no} count mismatch")
                if summary["mismatches"] != "0":
                    raise RuntimeError(f"{mode} round {round_no} data mismatch")
                expected_hashes.setdefault(mode, (summary["input_hash"], summary["output_hash"]))
                if expected_hashes[mode] != (summary["input_hash"], summary["output_hash"]):
                    raise RuntimeError(f"{mode} round {round_no} unstable hash")

                row = {
                    "mode": mode,
                    "round": round_no,
                    **{key: measured[key] for key in ("exit_code", "wall_s", "user_s", "system_s", "max_rss_kb")},
                    "txns": summary["txns"],
                    "seed": summary["seed"],
                    "checked": summary["checked"],
                    "mismatches": summary["mismatches"],
                    "input_hash": summary["input_hash"],
                    "output_hash": summary["output_hash"],
                    "status": summary["status"],
                    "log": f"raw/{log_name}",
                }
                run_rows.append(row)
                print(
                    f"RUN {mode} r{round_no} wall={row['wall_s']:.6f}s "
                    f"user={row['user_s']:.6f}s sys={row['system_s']:.6f}s "
                    f"rss={row['max_rss_kb']}KB"
                )

        if len({value for value in expected_hashes.values()}) != 1:
            raise RuntimeError(f"file/stream hash mismatch: {expected_hashes}")

        run_fields = [
            "mode", "round", "seed", "exit_code", "wall_s", "user_s", "system_s", "max_rss_kb",
            "txns", "checked", "mismatches", "input_hash", "output_hash", "status", "log",
        ]
        gen_fields = [
            "round", "seed", "exit_code", "wall_s", "user_s", "system_s", "max_rss_kb",
            "records", "file_bytes", "log",
        ]
        write_csv(results / "runs.csv", run_rows, run_fields)
        write_csv(results / "generation.csv", generation_rows, gen_fields)

        pregen_wall = statistics.median(row["wall_s"] for row in generation_rows)
        file_bytes = generation_rows[-1]["file_bytes"]
        summary_rows = []
        for mode in ("file", "stream"):
            rows = [row for row in run_rows if row["mode"] == mode]
            walls = [row["wall_s"] for row in rows]
            users = [row["user_s"] for row in rows]
            systems = [row["system_s"] for row in rows]
            rss = [row["max_rss_kb"] for row in rows]
            summary = {
                "mode": mode,
                "rounds": len(rows),
                "txns": args.txns,
                "wall_median_s": f"{statistics.median(walls):.6f}",
                "wall_min_s": f"{min(walls):.6f}",
                "wall_max_s": f"{max(walls):.6f}",
                "user_median_s": f"{statistics.median(users):.6f}",
                "system_median_s": f"{statistics.median(systems):.6f}",
                "rss_median_kb": f"{statistics.median(rss):.0f}",
                "rss_max_kb": max(rss),
                "pregen_wall_median_s": f"{pregen_wall:.6f}" if mode == "file" else "0.000000",
                "file_bytes": file_bytes if mode == "file" else 0,
                "input_hash": rows[0]["input_hash"],
                "output_hash": rows[0]["output_hash"],
            }
            summary_rows.append(summary)
            print(
                f"SUMMARY mode={mode} rounds={len(rows)} "
                f"wall_median_s={summary['wall_median_s']} "
                f"wall_range_s={summary['wall_min_s']}-{summary['wall_max_s']} "
                f"user_median_s={summary['user_median_s']} "
                f"sys_median_s={summary['system_median_s']} "
                f"rss_median_kb={summary['rss_median_kb']} "
                f"rss_max_kb={summary['rss_max_kb']} "
                f"pregen_median_s={summary['pregen_wall_median_s']} "
                f"file_bytes={summary['file_bytes']} "
                f"input_hash={summary['input_hash']} output_hash={summary['output_hash']}"
            )

        summary_fields = list(summary_rows[0])
        write_csv(results / "summary.csv", summary_rows, summary_fields)
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
