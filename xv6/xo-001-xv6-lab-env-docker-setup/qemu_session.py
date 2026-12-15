#!/usr/bin/env python3
"""Build and boot xv6, then drive the serial console after the shell is ready."""

import argparse
import fcntl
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


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--image", default="geek-eda:xv6")
    parser.add_argument("--volume", default="xv6-work")
    parser.add_argument("--container", default=f"xo001-xv6-{os.getpid()}")
    parser.add_argument("--output", default="results/qemu-session.log")
    parser.add_argument("--skip-clean", action="store_true")
    args = parser.parse_args()

    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)

    clean_command = ""
    if not args.skip_clean:
        clean_command = "printf '$ make clean\\n'; make clean; "

    inner_command = (
        "set -e; "
        "if [ ! -f /work/xv6/Makefile ]; then "
        "  printf '$ cp -a /opt/xv6 /work/xv6\\n'; "
        "  cp -a /opt/xv6 /work/xv6; "
        "fi; "
        "cd /work/xv6; "
        + clean_command +
        "printf '$ make qemu CPUS=1\\n'; "
        "exec make qemu CPUS=1"
    )
    docker_command = [
        "docker", "run", "--rm", "-it",
        "--name", args.container,
        "-v", f"{args.volume}:/work",
        args.image,
        "bash", "-lc", inner_command,
    ]

    master, slave = pty.openpty()
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 44, 120, 0, 0))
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

    def take_chunk(timeout: float) -> bytes:
        ready, _, _ = select.select([master], [], [], timeout)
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

    def wait_for(pattern: str, timeout: float, label: str) -> bool:
        nonlocal search_offset
        deadline = time.monotonic() + timeout
        regex = re.compile(pattern)
        while time.monotonic() < deadline:
            take_chunk(0.2)
            text = transcript.decode("utf-8", "replace")
            text = ANSI_ESCAPE.sub("", text).replace("\r", "")
            match = regex.search(text, search_offset)
            if match:
                search_offset = match.end()
                print(f"\n[driver] matched: {label}", flush=True)
                return True
            if process.poll() is not None:
                while take_chunk(0.05):
                    pass
                return False
        print(f"\n[driver] timeout: {label}", flush=True)
        return False

    def send(data: bytes) -> None:
        os.write(master, data)

    status = 1
    try:
        if not wait_for(r"init: starting sh", 180, "init started shell"):
            raise RuntimeError("xv6 init did not start the shell")
        if not wait_for(r"\$ ", 20, "xv6 shell prompt"):
            raise RuntimeError("xv6 shell prompt was not ready")

        send(b"ls\n")
        if not wait_for(r"README", 20, "ls output"):
            raise RuntimeError("ls output did not contain README")
        if not wait_for(r"\$ ", 20, "prompt after ls"):
            raise RuntimeError("prompt did not return after ls")

        send(b"exit\n")
        exit_observed = wait_for(
            r"(exec exit failed|init: starting sh|\$ $)",
            20,
            "exit command handled",
        )
        time.sleep(1)

        # QEMU's stdio mux uses Ctrl-A X to terminate the virtual machine.
        send(b"\x01x")
        deadline = time.monotonic() + 20
        while process.poll() is None and time.monotonic() < deadline:
            take_chunk(0.2)
        if process.poll() is None:
            subprocess.run(
                ["docker", "kill", args.container],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                check=False,
            )
            process.wait(timeout=10)
        while take_chunk(0.05):
            pass
        status = process.returncode or 0
        if status != 0:
            raise RuntimeError(f"QEMU session exited with status {status}")
        if not exit_observed:
            raise RuntimeError("exit command was not observed")
    except Exception as exc:
        print(f"\n[driver] {exc}", file=sys.stderr, flush=True)
        status = 1
    finally:
        if process.poll() is None:
            subprocess.run(
                ["docker", "kill", args.container],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                check=False,
            )
            process.wait(timeout=10)
        os.close(master)
        clean = ANSI_ESCAPE.sub("", transcript.decode("utf-8", "replace"))
        clean = clean.replace("\r\n", "\n").replace("\r", "\n")
        clean = re.sub(r"\n{4,}", "\n\n\n", clean)
        clean += f"\n[driver] docker exit status: {process.returncode}\n"
        output.write_text(clean, encoding="utf-8")
        print(f"[driver] transcript written to {output}")

    return status


if __name__ == "__main__":
    raise SystemExit(main())
