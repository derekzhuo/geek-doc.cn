#!/usr/bin/env python3
"""Drive one serial-console session for user page-table tracing or usertests."""

import argparse
import fcntl
import json
import os
import pty
import re
import select
import struct
import subprocess
import sys
import termios
import time
from pathlib import Path

ANSI_ESCAPE = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
TEST_START = re.compile(r"^test ([A-Za-z0-9_]+):(.*)$")


def parse_results(transcript):
    text = ANSI_ESCAPE.sub("", transcript.decode("utf-8", "replace"))
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    order = []
    outcomes = {}
    current = None

    for line in text.split("\n"):
        match = TEST_START.match(line)
        if match:
            current = match.group(1)
            if current not in outcomes:
                order.append(current)
            outcomes[current] = "unfinished"
        if current is None:
            continue
        stripped = line.strip()
        if stripped == "OK" or re.search(r"(?:^|\s)OK$", line):
            outcomes[current] = "OK"
            current = None
        elif stripped == "FAILED" or re.search(r"(?:^|\s)FAILED$", line):
            outcomes[current] = "FAILED"
            current = None

    return order, outcomes


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("phase", choices=["trace", "regression"])
    parser.add_argument("--image", default="geek-eda:xv6")
    parser.add_argument("--platform", default="linux/amd64")
    parser.add_argument("--volume", required=True)
    parser.add_argument("--container", required=True)
    parser.add_argument("--results", default="results")
    parser.add_argument("--test-timeout", type=float, default=1200)
    parser.add_argument("--boot-timeout", type=float, default=180)
    args = parser.parse_args()

    results_dir = Path(args.results)
    results_dir.mkdir(parents=True, exist_ok=True)
    cpus = 1

    if args.phase == "trace":
        command = "xo014probe"
        terminal_pattern = r"XO014_USER done[\s\S]*\$ "
        timeout = 90
        output_stem = "trace"
    else:
        command = "usertests"
        terminal_pattern = (
            r"ALL TESTS PASSED|SOME TESTS FAILED|NO TESTS EXECUTED|xv6 kernel panic"
        )
        timeout = args.test_timeout
        output_stem = "usertests-cpus1"

    inner_command = f"""
set -u
cd /work/xv6 || exit 97
cp /work/fs.pristine fs.img || exit 98
printf '\\nXO014_COMMAND phase={args.phase} shell_command={command} make qemu CPUS=1\\n'
start_ns=$(date +%s%N)
printf 'XO014_START_NS phase={args.phase} value=%s\\n' "$start_ns"
make qemu CPUS=1
qemu_rc=$?
end_ns=$(date +%s%N)
elapsed_ms=$(( (end_ns - start_ns) / 1000000 ))
printf 'XO014_TIMING phase={args.phase} start_ns=%s end_ns=%s elapsed_ms=%s qemu_rc=%s\\n' \\
  "$start_ns" "$end_ns" "$elapsed_ms" "$qemu_rc"
exit "$qemu_rc"
"""

    docker_command = [
        "docker", "run", "--rm", "-it",
        "--platform", args.platform,
        "--name", args.container,
        "-v", f"{args.volume}:/work",
        args.image,
        "bash", "-lc", inner_command,
    ]

    master, slave = pty.openpty()
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 50, 140, 0, 0))
    started = time.monotonic()
    process = subprocess.Popen(
        docker_command,
        stdin=slave,
        stdout=slave,
        stderr=slave,
        close_fds=True,
    )
    os.close(slave)

    transcript = bytearray()
    search_offset = 0
    command_started = None
    command_finished = None
    status = "not_started"
    detail = ""

    def take_chunk(wait_seconds):
        ready, _, _ = select.select([master], [], [], wait_seconds)
        if not ready:
            return b""
        try:
            chunk = os.read(master, 65536)
        except OSError:
            return b""
        if chunk:
            transcript.extend(chunk)
            sys.stdout.buffer.write(chunk)
            sys.stdout.buffer.flush()
        return chunk

    def visible_text():
        text = transcript.decode("utf-8", "replace")
        return ANSI_ESCAPE.sub("", text).replace("\r", "")

    def wait_for(pattern, timeout_seconds, label):
        nonlocal search_offset
        deadline = time.monotonic() + timeout_seconds
        regex = re.compile(pattern)
        while time.monotonic() < deadline:
            take_chunk(0.2)
            match = regex.search(visible_text(), search_offset)
            if match:
                search_offset = match.end()
                print(f"\n[xo014] matched: {label}", flush=True)
                return True
            if process.poll() is not None:
                while take_chunk(0.05):
                    pass
                return False
        print(f"\n[xo014] timeout: {label}", flush=True)
        return False

    def stop_qemu():
        time.sleep(0.5)
        if process.poll() is None:
            os.write(master, b"\x01x")
        deadline = time.monotonic() + 30
        while process.poll() is None and time.monotonic() < deadline:
            take_chunk(0.2)
        if process.poll() is None:
            subprocess.run(
                ["docker", "kill", args.container],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                check=False,
            )
            process.wait(timeout=15)
        while take_chunk(0.05):
            pass

    try:
        if not wait_for(r"init: starting sh", args.boot_timeout, "init"):
            status = "boot_failed"
            detail = "did not observe init: starting sh"
            raise RuntimeError(detail)
        if not wait_for(r"\$ ", 30, "shell prompt"):
            status = "boot_failed"
            detail = "did not observe shell prompt"
            raise RuntimeError(detail)

        command_started = time.monotonic()
        os.write(master, (command + "\n").encode())
        found = wait_for(terminal_pattern, timeout, "command terminal state")
        command_finished = time.monotonic()
        text = visible_text()

        if args.phase == "trace":
            if (found and "XO014_USER done" in text
                    and text.count("XO014 END event=") >= 8):
                status = "completed"
                detail = "init, shell, sbrk and lazy-fault traces reached the shell"
            elif not found:
                status = "timeout"
                detail = f"no second shell prompt within {timeout:.0f}s"
                raise RuntimeError(detail)
            else:
                status = "incomplete_trace"
                detail = "shell prompt returned without the complete address-space census"
        elif "ALL TESTS PASSED" in text:
            status = "passed"
            detail = "ALL TESTS PASSED"
        elif "SOME TESTS FAILED" in text:
            status = "test_failed"
            detail = "SOME TESTS FAILED"
        elif "NO TESTS EXECUTED" in text:
            status = "test_failed"
            detail = "NO TESTS EXECUTED"
        elif "xv6 kernel panic" in text:
            status = "kernel_panic"
            detail = "xv6 kernel panic"
        elif not found:
            status = "timeout"
            detail = f"no terminal test state within {timeout:.0f}s"
            raise RuntimeError(detail)
        else:
            status = "failed"
            detail = "test session ended without a result marker"

        stop_qemu()
    except Exception as exc:
        if status == "not_started":
            status = "driver_error"
            detail = str(exc)
        print(f"\n[xo014] {exc}", file=sys.stderr, flush=True)
    finally:
        if process.poll() is None:
            subprocess.run(
                ["docker", "kill", args.container],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                check=False,
            )
            try:
                process.wait(timeout=15)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
        while take_chunk(0.05):
            pass
        os.close(master)

    order, outcomes = parse_results(transcript)
    timing_match = re.search(
        r"XO014_TIMING phase=" + args.phase + r" start_ns=(\d+) end_ns=(\d+) "
        r"elapsed_ms=(\d+) qemu_rc=(-?\d+)",
        visible_text(),
    )
    timing = None
    if timing_match:
        timing = {
            "start_ns": int(timing_match.group(1)),
            "end_ns": int(timing_match.group(2)),
            "qemu_wall_ms": int(timing_match.group(3)),
            "qemu_rc": int(timing_match.group(4)),
        }

    command_elapsed = None
    if command_started is not None and command_finished is not None:
        command_elapsed = round(command_finished - command_started, 3)

    metadata = {
        "phase": args.phase,
        "cpus": cpus,
        "status": status,
        "detail": detail,
        "session_wall_seconds": round(time.monotonic() - started, 3),
        "command_phase_seconds": command_elapsed,
        "test_timeout_seconds": args.test_timeout if args.phase == "regression" else None,
        "docker_exit_status": process.returncode,
        "timing": timing,
        "tests_started": len(order),
        "tests_ok": sum(outcomes.get(name) == "OK" for name in order),
        "tests_failed": sum(outcomes.get(name) == "FAILED" for name in order),
        "tests_unfinished": sum(outcomes.get(name) == "unfinished" for name in order),
        "test_order": order,
        "outcomes": outcomes,
    }

    raw_path = results_dir / f"{output_stem}.raw.log"
    log_path = results_dir / f"{output_stem}.log"
    raw_path.write_bytes(bytes(transcript))
    annotation = (
        f"\n[xo014-driver] phase={args.phase} status={status} "
        f"tests_started={len(order)} tests_ok={metadata['tests_ok']} "
        f"tests_failed={metadata['tests_failed']} "
        f"command_phase_seconds={command_elapsed} "
        f"session_wall_seconds={metadata['session_wall_seconds']} "
        f"docker_exit={process.returncode}\n"
    ).encode()
    log_path.write_bytes(bytes(transcript) + annotation)
    (results_dir / f"{output_stem}.json").write_text(
        json.dumps(metadata, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(annotation.decode(), flush=True)

    if args.phase == "trace":
        expected_status = "completed"
    else:
        expected_status = "passed"
    if status != expected_status:
        return 2
    if process.returncode != 0:
        return 3
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
