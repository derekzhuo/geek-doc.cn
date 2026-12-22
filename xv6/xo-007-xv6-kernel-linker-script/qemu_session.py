#!/usr/bin/env python3
"""Boot the freshly linked xv6 kernel in QEMU and save its transcript."""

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


def clean_text(raw):
    text = ANSI_ESCAPE.sub("", raw.decode("utf-8", "replace"))
    return text.replace("\r\n", "\n").replace("\r", "\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--image", default="geek-eda:xv6")
    parser.add_argument("--platform", default="linux/amd64")
    parser.add_argument("--volume", required=True)
    parser.add_argument("--container", required=True)
    parser.add_argument("--results", default="results/local-1")
    parser.add_argument("--boot-timeout", type=float, default=180)
    args = parser.parse_args()

    results = Path(args.results)
    results.mkdir(parents=True, exist_ok=True)

    inner = """
set -u
cd /work/xv6 || exit 97
printf 'XO007_QEMU_START cpus=1 memory_mib=128\\n'
start_ns=$(date +%s%N)
make qemu CPUS=1
qemu_rc=$?
end_ns=$(date +%s%N)
elapsed_ms=$(( (end_ns - start_ns) / 1000000 ))
printf 'XO007_QEMU start_ns=%s end_ns=%s elapsed_ms=%s qemu_rc=%s\\n' \\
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
                print(f"\n[xo007] matched: {label}", flush=True)
                return True
            if process.poll() is not None:
                while take_chunk(0.05):
                    pass
                return False
        print(f"\n[xo007] timeout: {label}", flush=True)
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
        os.write(master, b"ls\n")
        if not wait_for(r"\$ ", 30, "shell prompt after ls"):
            status = "boot_failed"
            detail = "did not observe shell prompt after ls"
            raise RuntimeError(detail)
        current = text()
        if "xv6 kernel panic" in current:
            status = "kernel_panic"
            detail = "xv6 kernel panic during boot"
            raise RuntimeError(detail)
        if "$ ls" not in current:
            status = "incomplete"
            detail = "shell did not echo the ls command"
            raise RuntimeError(detail)
        status = "completed"
        detail = "init started sh, shell prompt appeared, and ls ran"
        stop_qemu()
    except Exception as exc:
        if status == "not_started":
            status = "driver_error"
            detail = str(exc)
        print(f"\n[xo007] {exc}", file=sys.stderr, flush=True)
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
    timing_match = re.search(
        r"XO007_QEMU start_ns=(\d+) end_ns=(\d+) elapsed_ms=(\d+) qemu_rc=(-?\d+)",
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
    metadata = {
        "cpus": 1,
        "memory_mib": 128,
        "status": status,
        "detail": detail,
        "session_wall_seconds": round(time.monotonic() - started, 3),
        "docker_exit_status": process.returncode,
        "timing": timing,
    }
    (results / "run1.raw.log").write_bytes(bytes(transcript))
    (results / "run1.log").write_text(normalized, encoding="utf-8")
    (results / "run1.json").write_text(
        json.dumps(metadata, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(
        f"\n[xo007] status={status} detail={detail} "
        f"docker_exit={process.returncode}",
        flush=True,
    )
    return 0 if status == "completed" and process.returncode == 0 else 2


if __name__ == "__main__":
    raise SystemExit(main())
