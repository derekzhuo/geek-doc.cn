#!/usr/bin/env python3
"""Run one xo016 QEMU session through a pseudo-terminal and save its transcript."""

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


def clean_text(raw):
    text = ANSI_ESCAPE.sub("", raw.decode("utf-8", "replace"))
    return text.replace("\r\n", "\n").replace("\r", "\n")


def parse_tests(text):
    order = []
    outcomes = {}
    current = None

    for line in text.split("\n"):
        match = TEST_START.match(line)
        if match:
            name = match.group(1)
            remainder = match.group(2)
            if name not in outcomes:
                order.append(name)
            outcomes[name] = "unfinished"
            current = name
            if re.search(r"(?:^|\s)OK\s*$", remainder):
                outcomes[name] = "OK"
                current = None
            elif "FAILED" in remainder:
                outcomes[name] = "FAILED"
                current = None
            continue

        if current is None:
            continue
        stripped = line.strip()
        if stripped == "OK" or re.search(r"(?:^|\s)OK\s*$", line):
            outcomes[current] = "OK"
            current = None
        elif stripped == "FAILED" or "FAILED" in line:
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
    parser.add_argument("--results", default="results/local-1")
    parser.add_argument("--test-timeout", type=float, default=1200)
    parser.add_argument("--boot-timeout", type=float, default=180)
    args = parser.parse_args()

    results = Path(args.results)
    results.mkdir(parents=True, exist_ok=True)
    output_stem = "trace" if args.phase == "trace" else "usertests-cpus1"
    timeout = 90 if args.phase == "trace" else args.test_timeout

    inner = f"""
set -u
cd /work/xv6 || exit 97
cp /work/fs.pristine fs.img || exit 98
printf 'XO016_QEMU_START phase={args.phase} cpus=1 memory_mib=128\\n'
start_ns=$(date +%s%N)
make qemu CPUS=1
qemu_rc=$?
end_ns=$(date +%s%N)
elapsed_ms=$(( (end_ns - start_ns) / 1000000 ))
printf 'XO016_QEMU phase={args.phase} start_ns=%s end_ns=%s elapsed_ms=%s qemu_rc=%s\\n' \\
  "$start_ns" "$end_ns" "$elapsed_ms" "$qemu_rc"
exit "$qemu_rc"
"""

    command = [
        "docker", "run", "--rm", "-it",
        "--platform", args.platform,
        "--name", args.container,
        "-v", f"{args.volume}:/work",
        args.image,
        "bash", "-lc", inner,
    ]

    master, slave = pty.openpty()
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 50, 140, 0, 0))
    started = time.monotonic()
    process = subprocess.Popen(
        command, stdin=slave, stdout=slave, stderr=slave, close_fds=True
    )
    os.close(slave)

    transcript = bytearray()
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

    def text():
        return clean_text(bytes(transcript))

    def wait_for(pattern, timeout_seconds, label):
        deadline = time.monotonic() + timeout_seconds
        regex = re.compile(pattern, re.MULTILINE)
        while time.monotonic() < deadline:
            take_chunk(0.2)
            if regex.search(text()):
                print(f"\n[xo016] matched: {label}", flush=True)
                return True
            if process.poll() is not None:
                while take_chunk(0.05):
                    pass
                return False
        print(f"\n[xo016] timeout: {label}", flush=True)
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
            try:
                process.wait(timeout=15)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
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

        if args.phase == "trace":
            command_started = time.monotonic()
            found = wait_for(r"XO016 DONE ", 30, "startup allocator self-test")
            command_finished = time.monotonic()
            if found and "xv6 kernel panic" not in text():
                status = "completed"
                detail = "allocator self-test reached its final line and the shell is up"
            elif "xv6 kernel panic" in text():
                status = "kernel_panic"
                detail = "xv6 kernel panic during startup self-test"
            else:
                status = "incomplete_trace"
                detail = "boot reached the shell without a complete self-test"
        else:
            command_started = time.monotonic()
            os.write(master, b"usertests\n")
            found = wait_for(
                r"XO016_USERTESTS_RC=[0-9]+|ALL TESTS PASSED|"
                r"SOME TESTS FAILED|NO TESTS EXECUTED|xv6 kernel panic",
                timeout,
                "usertests terminal state",
            )
            command_finished = time.monotonic()
            current = text()
            rc_match = re.search(r"XO016_USERTESTS_RC=([0-9]+)", current)
            if rc_match:
                rc = int(rc_match.group(1))
                rc_basis = "guest status echo"
            elif "ALL TESTS PASSED" in current:
                # xv6 echo does not expand $?. In the fixed usertests.c,
                # ALL TESTS PASSED is immediately followed by exit(0).
                rc = 0
                rc_basis = "ALL TESTS PASSED branch calls exit(0) in user/usertests.c"
            elif "SOME TESTS FAILED" in current or "NO TESTS EXECUTED" in current:
                rc = 1
                rc_basis = "failure branch calls exit(1) in user/usertests.c"
            else:
                rc = None
                rc_basis = "no terminal test marker"

            if "ALL TESTS PASSED" in current and rc == 0:
                status = "passed"
                detail = "ALL TESTS PASSED, usertests exit status 0"
            elif "SOME TESTS FAILED" in current:
                status = "test_failed"
                detail = "SOME TESTS FAILED"
            elif "NO TESTS EXECUTED" in current:
                status = "test_failed"
                detail = "NO TESTS EXECUTED"
            elif "xv6 kernel panic" in current:
                status = "kernel_panic"
                detail = "xv6 kernel panic during usertests"
            elif not found:
                status = "timeout"
                detail = f"no terminal test state within {timeout:.0f}s"
                raise RuntimeError(detail)
            else:
                status = "failed"
                detail = "test session ended without ALL TESTS PASSED and status 0"

        stop_qemu()
    except Exception as exc:
        if status == "not_started":
            status = "driver_error"
            detail = str(exc)
        print(f"\n[xo016] {exc}", file=sys.stderr, flush=True)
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

    normalized = text()
    order, outcomes = parse_tests(normalized)
    timing_match = re.search(
        r"XO016_QEMU phase=" + args.phase +
        r" start_ns=(\d+) end_ns=(\d+) elapsed_ms=(\d+) qemu_rc=(-?\d+)",
        normalized,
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
        "cpus": 1,
        "memory_mib": 128,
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
        "usertests_exit_status": rc if args.phase == "regression" else None,
        "usertests_exit_status_basis": rc_basis if args.phase == "regression" else None,
        "test_order": order,
        "outcomes": outcomes,
    }

    (results / f"{output_stem}.raw.log").write_bytes(bytes(transcript))
    annotation = (
        f"\nXO016_DRIVER phase={args.phase} status={status} "
        f"tests_started={len(order)} tests_ok={metadata['tests_ok']} "
        f"tests_failed={metadata['tests_failed']} "
        f"command_phase_seconds={command_elapsed} "
        f"session_wall_seconds={metadata['session_wall_seconds']} "
        f"docker_exit={process.returncode}\n"
    )
    (results / f"{output_stem}.log").write_text(
        normalized + annotation, encoding="utf-8"
    )
    (results / f"{output_stem}.json").write_text(
        json.dumps(metadata, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(annotation, flush=True)

    expected = "completed" if args.phase == "trace" else "passed"
    if status != expected:
        return 2
    if process.returncode != 0:
        return 3
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
