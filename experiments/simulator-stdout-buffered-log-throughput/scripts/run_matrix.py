#!/usr/bin/env python3
"""Measure stdio flush policies and SIGKILL tail retention."""

import argparse
import csv
import hashlib
import io
import json
import os
import re
import shutil
import statistics
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MASK32 = 0xFFFFFFFF
MASK64 = 0xFFFFFFFFFFFFFFFF
MODES = ["format", "default", "line", "fixed", "critical"]
LOG_MODES = ["default", "line", "fixed", "critical"]
CRASH_POINTS = [100003, 100017, 100033, 100501]
RUN_RE = re.compile(
    r"RUN mode=(\S+) events=(\d+) bytes=(\d+) signature=([0-9a-f]{16}) "
    r"crash_after=(\d+) buffer_bytes=(\d+)"
)
WRITE_RE = re.compile(r"^write\(1, .*, (\d+)\) = (-?\d+)\s*$")


def write_csv(path, rows, fieldnames):
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)


def command_output(args):
    try:
        return subprocess.run(
            args, check=True, capture_output=True, text=True
        ).stdout.strip().splitlines()[0]
    except (OSError, subprocess.CalledProcessError, IndexError):
        return "unavailable"


def capture_environment(path):
    cgroup = Path("/sys/fs/cgroup")
    lines = [
        f"captured_utc={datetime.now(timezone.utc).isoformat()}",
        f"compiler={command_output(['g++', '--version'])}",
        f"libc={command_output(['ldd', '--version'])}",
        f"strace={command_output(['strace', '-V'])}",
        f"script={command_output(['script', '--version'])}",
        f"kernel={command_output(['uname', '-srmo'])}",
        f"cpu_count={os.cpu_count()}",
        "log_files=container-native /tmp on overlayfs; results copied to output directory",
        "persistence=SIGKILL visibility after wait4, not fsync, power loss, or host crash",
    ]
    for name in ("cpu.max", "memory.max"):
        candidate = cgroup / name
        if candidate.exists():
            lines.append(f"cgroup_{name.replace('.', '_')}={candidate.read_text().strip()}")
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def execute(args, stdout_path, stderr_path):
    start = time.monotonic()
    pid = os.fork()
    if pid == 0:
        try:
            out_fd = os.open(stdout_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
            err_fd = os.open(stderr_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
            os.dup2(out_fd, 1)
            os.dup2(err_fd, 2)
            os.close(out_fd)
            os.close(err_fd)
            os.execv(args[0], args)
        except BaseException as exc:  # child must not return to parent loop
            print(f"exec failed: {exc}", file=sys.stderr)
        os._exit(127)

    _, status, usage = os.wait4(pid, 0)
    wall_s = time.monotonic() - start
    if os.WIFEXITED(status):
        returncode = os.WEXITSTATUS(status)
    elif os.WIFSIGNALED(status):
        returncode = -os.WTERMSIG(status)
    else:
        returncode = -999
    return {
        "returncode": returncode,
        "wall_s": wall_s,
        "user_s": usage.ru_utime,
        "system_s": usage.ru_stime,
    }


def sha256_file(path):
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def expected_line(seq, crash_after=0, error_every=4096):
    periodic = seq % error_every == 0
    forced = crash_after > 0 and seq == crash_after - 1
    mismatch = periodic or forced
    level = "ASSERT" if forced else ("ERROR" if periodic else "INFO")
    txn = (seq * 3 + 11) & MASK32
    expected = (0xA0000000 + seq * 17) & MASK32
    actual = expected ^ (1 if mismatch else 0)
    tag = ((txn * 0x9E3779B97F4A7C15) & MASK64) ^ (expected << 32) ^ actual
    return (
        f"SCOREBOARD seq={seq:08d} cycle={seq + 100:08d} txn={txn:08x} "
        f"expected={expected:08x} actual={actual:08x} level={level:<6} "
        f"tag={tag:016x}\n"
    ).encode("ascii")


def audit_syscalls(binary, work, events):
    strace = shutil.which("strace")
    if not strace:
        raise RuntimeError("strace is required for the syscall audit")
    rows = []
    for mode in MODES + ["tty-default"]:
        tty = mode == "tty-default"
        actual_mode = "default" if tty else mode
        stdout_path = work / f"syscall-{mode}.out"
        stderr_path = work / f"syscall-{mode}.err"
        trace_path = work / f"syscall-{mode}.trace"
        target_args = [
            strace,
            "-e",
            "trace=write",
            "-o",
            str(trace_path),
            str(binary),
            "--mode",
            actual_mode,
            "--events",
            str(events),
        ]
        if tty:
            script = shutil.which("script")
            if not script:
                raise RuntimeError("script is required for the TTY audit")
            command = " ".join(shlex_quote(value) for value in target_args)
            args = [script, "-q", "-c", command, "/dev/null"]
        else:
            args = target_args
        result = execute(args, stdout_path, stderr_path)
        if result["returncode"] != 0:
            raise RuntimeError(f"syscall run failed for {mode}: {result}")

        sizes = []
        returned_bytes = 0
        with trace_path.open("r", encoding="utf-8", errors="replace") as handle:
            for line in handle:
                match = WRITE_RE.match(line)
                if not match:
                    continue
                requested = int(match.group(1))
                returned = int(match.group(2))
                if returned >= 0:
                    sizes.append(returned)
                    returned_bytes += returned
                elif requested > 0:
                    sizes.append(requested)
        rows.append({
            "mode": mode,
            "events": events,
            "stdout": "pty" if tty else "regular-file",
            "write_calls": len(sizes),
            "write_bytes": returned_bytes,
            "min_write": min(sizes) if sizes else 0,
            "median_write": statistics.median(sizes) if sizes else 0,
            "max_write": max(sizes) if sizes else 0,
        })
        for path in (stdout_path, stderr_path, trace_path):
            path.unlink(missing_ok=True)
    return rows


def shlex_quote(value):
    return "'" + value.replace("'", "'\\''") + "'"


def run_normal(binary, work, events, rounds, matrix_lines):
    rows = []
    for round_index in range(rounds):
        rotated = MODES[round_index % len(MODES):] + MODES[:round_index % len(MODES)]
        for mode in rotated:
            stdout_path = work / f"normal-{mode}.out"
            stderr_path = work / f"normal-{mode}.err"
            result = execute(
                [str(binary), "--mode", mode, "--events", str(events)],
                stdout_path,
                stderr_path,
            )
            stderr = stderr_path.read_text(encoding="utf-8", errors="replace")
            match = RUN_RE.search(stderr)
            if result["returncode"] != 0 or not match:
                raise RuntimeError(
                    f"normal run failed: round={round_index + 1} mode={mode} "
                    f"result={result} stderr={stderr[-1000:]}"
                )
            run_mode, run_events, generated_bytes, signature, crash_after, buffer_bytes = (
                match.groups()
            )
            if run_mode != mode or int(run_events) != events or int(crash_after) != 0:
                raise RuntimeError(f"RUN metadata mismatch: {stderr.strip()}")
            file_bytes = stdout_path.stat().st_size if mode != "format" else 0
            if mode != "format" and file_bytes != int(generated_bytes):
                raise RuntimeError(f"short output after normal exit: {mode}")
            output_sha256 = sha256_file(stdout_path) if mode != "format" else ""
            cpu_s = result["user_s"] + result["system_s"]
            row = {
                "round": round_index + 1,
                "mode": mode,
                "events": events,
                "wall_ms": f"{result['wall_s'] * 1000:.3f}",
                "user_ms": f"{result['user_s'] * 1000:.3f}",
                "system_ms": f"{result['system_s'] * 1000:.3f}",
                "cpu_ms": f"{cpu_s * 1000:.3f}",
                "generated_bytes": generated_bytes,
                "file_bytes": file_bytes,
                "signature": signature,
                "output_sha256": output_sha256,
                "buffer_bytes": buffer_bytes,
            }
            rows.append(row)
            matrix_lines.append(
                f"NORMAL round={round_index + 1} mode={mode} "
                f"wall_ms={row['wall_ms']} cpu_ms={row['cpu_ms']} "
                f"events={events} bytes={generated_bytes} signature={signature}"
            )
            stdout_path.unlink(missing_ok=True)
            stderr_path.unlink(missing_ok=True)
    return rows


def validate_crash_output(path, crash_after):
    data = path.read_bytes()
    complete_lines = 0
    partial_bytes = 0
    last_line = b""
    stream = io.BytesIO(data)
    for raw in stream:
        if not raw.endswith(b"\n"):
            expected = expected_line(complete_lines, crash_after=crash_after)
            if len(raw) > len(expected) or raw != expected[:len(raw)]:
                raise RuntimeError(
                    f"partial crash output mismatch at seq={complete_lines}: "
                    f"actual={raw[:200]!r} expected prefix={expected[:200]!r}"
                )
            partial_bytes += len(raw)
            continue
        expected = expected_line(complete_lines, crash_after=crash_after)
        if raw != expected:
            raise RuntimeError(
                f"crash output mismatch at seq={complete_lines}: "
                f"actual={raw[:200]!r} expected={expected[:200]!r}"
            )
        complete_lines += 1
        last_line = raw
    trailing_newline = data.endswith(b"\n") if data else False
    if data and not trailing_newline and partial_bytes == 0:
        partial_bytes = len(data) - (data.rfind(b"\n") + 1)
    return {
        "visible_complete": complete_lines,
        "partial_bytes": partial_bytes,
        "last_seq": complete_lines - 1 if complete_lines else -1,
        "sha256": hashlib.sha256(data).hexdigest(),
        "last_line": last_line.decode("ascii").strip(),
    }


def run_crashes(binary, work, matrix_lines, crash_points):
    rows = []
    tails = []
    for crash_after in crash_points:
        for mode in LOG_MODES:
            stdout_path = work / f"crash-{crash_after}-{mode}.out"
            stderr_path = work / f"crash-{crash_after}-{mode}.err"
            result = execute(
                [
                    str(binary),
                    "--mode",
                    mode,
                    "--events",
                    str(crash_after),
                    "--crash-after",
                    str(crash_after),
                ],
                stdout_path,
                stderr_path,
            )
            if result["returncode"] != -9:
                stderr = stderr_path.read_text(encoding="utf-8", errors="replace")
                raise RuntimeError(
                    f"crash run did not die by SIGKILL: point={crash_after} "
                    f"mode={mode} result={result} stderr={stderr[-500:]}"
                )
            validation = validate_crash_output(stdout_path, crash_after)
            row = {
                "crash_after": crash_after,
                "mode": mode,
                "signal": 9,
                "attempted": crash_after,
                "visible_complete": validation["visible_complete"],
                "missing_complete": crash_after - validation["visible_complete"],
                "partial_bytes": validation["partial_bytes"],
                "last_seq": validation["last_seq"],
                "sha256": validation["sha256"],
                "wall_ms": f"{result['wall_s'] * 1000:.3f}",
            }
            rows.append(row)
            matrix_lines.append(
                f"CRASH point={crash_after} mode={mode} signal=9 "
                f"visible={row['visible_complete']} missing={row['missing_complete']} "
                f"partial_bytes={row['partial_bytes']}"
            )
            tails.append(
                f"point={crash_after} mode={mode} visible={row['visible_complete']} "
                f"missing={row['missing_complete']} partial={row['partial_bytes']}\n"
                f"  last={validation['last_line'] or '<none>'}"
            )
            stdout_path.unlink(missing_ok=True)
            stderr_path.unlink(missing_ok=True)
    return rows, tails


def build_summary(normal_rows):
    summary = []
    for mode in MODES:
        group = [row for row in normal_rows if row["mode"] == mode]
        walls = [float(row["wall_ms"]) for row in group]
        cpus = [float(row["cpu_ms"]) for row in group]
        events = int(group[0]["events"])
        median_wall = statistics.median(walls)
        generated_bytes = int(group[0]["generated_bytes"])
        summary.append({
            "mode": mode,
            "rounds": len(group),
            "events": events,
            "wall_median_ms": f"{median_wall:.3f}",
            "wall_min_ms": f"{min(walls):.3f}",
            "wall_max_ms": f"{max(walls):.3f}",
            "cpu_median_ms": f"{statistics.median(cpus):.3f}",
            "events_per_s": f"{events / (median_wall / 1000):.1f}",
            "mib_per_s": f"{generated_bytes / (1024 * 1024) / (median_wall / 1000):.2f}",
            "generated_bytes": generated_bytes,
            "signature": group[0]["signature"],
        })
    return summary


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--results", type=Path, required=True)
    parser.add_argument(
        "--work", type=Path, default=Path("/tmp/stdio-log-buffering")
    )
    parser.add_argument("--rounds", type=int, default=5)
    parser.add_argument("--events", type=int, default=200000)
    parser.add_argument("--syscall-events", type=int, default=10000)
    parser.add_argument(
        "--crash-points",
        default=",".join(str(value) for value in CRASH_POINTS),
        help="comma-separated event counts, each used as the final attempted line",
    )
    args = parser.parse_args()
    crash_points = [int(value) for value in args.crash_points.split(",") if value]
    if not crash_points or any(value <= 0 for value in crash_points):
        raise SystemExit("--crash-points must contain positive integers")

    results = args.results.resolve()
    if results.exists() and any(results.iterdir()):
        raise SystemExit(f"refusing to overwrite nonempty results directory: {results}")
    results.mkdir(parents=True, exist_ok=True)
    work = args.work.resolve()
    work.mkdir(parents=True, exist_ok=True)
    binary = work / "scoreboard_log"

    subprocess.run([
        "g++", "-std=c++17", "-O2", "-Wall", "-Wextra", "-pedantic",
        str(ROOT / "cpp" / "scoreboard_log.cpp"), "-o", str(binary),
    ], check=True)
    capture_environment(results / "environment.txt")
    matrix_lines = [
        f"command=python3 scripts/run_matrix.py --results {results.name} "
        f"--rounds {args.rounds} --events {args.events} "
        f"--syscall-events {args.syscall_events}"
    ]

    syscall_rows = audit_syscalls(binary, work, args.syscall_events)
    write_csv(results / "syscalls.csv", syscall_rows, list(syscall_rows[0]))
    print(f"syscall audit: {len(syscall_rows)} runs")

    normal_rows = run_normal(binary, work, args.events, args.rounds, matrix_lines)
    normal_fields = list(normal_rows[0])
    write_csv(results / "normal-runs.csv", normal_rows, normal_fields)
    summary_rows = build_summary(normal_rows)
    write_csv(results / "summary.csv", summary_rows, list(summary_rows[0]))
    print(f"normal matrix: {len(normal_rows)} runs")

    crash_rows, tails = run_crashes(binary, work, matrix_lines, crash_points)
    write_csv(results / "crash-runs.csv", crash_rows, list(crash_rows[0]))
    (results / "crash-tails.txt").write_text("\n".join(tails) + "\n", encoding="utf-8")
    print(f"crash matrix: {len(crash_rows)} runs")

    (results / "matrix-run.log").write_text("\n".join(matrix_lines) + "\n", encoding="utf-8")
    manifest = {
        "captured_utc": datetime.now(timezone.utc).isoformat(),
        "events": args.events,
        "rounds": args.rounds,
        "syscall_events": args.syscall_events,
        "crash_points": crash_points,
        "modes": MODES,
        "crash_modes": LOG_MODES,
        "line_format": "fixed-width scoreboard line; ASSERT forced on final attempted event",
        "normal_exit": "fclose(stdout), which flushes stdio buffers",
        "crash_exit": "SIGKILL immediately after final fwrite and mode-specific flush",
        "measurement": "wall and rusage from direct wait4; no strace in performance runs",
    }
    (results / "manifest.json").write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    print(f"DONE: {results}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
