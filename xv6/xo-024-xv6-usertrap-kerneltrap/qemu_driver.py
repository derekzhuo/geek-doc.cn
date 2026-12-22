#!/usr/bin/env python3
"""Drive one xv6 QEMU session over a serial pipe and save the transcript."""

import argparse
import os
import select
import signal
import subprocess
import sys
import time
from pathlib import Path


def make_pipes(prefix):
    for suffix in (".in", ".out"):
        path = prefix + suffix
        if os.path.exists(path):
            os.unlink(path)
        os.mkfifo(path)


class Serial:
    def __init__(self, prefix, log_path):
        self.prefix = prefix
        self.log_path = Path(log_path)
        make_pipes(prefix)
        # O_RDWR keeps both ends open and avoids blocking on FIFO open.
        self.in_fd = os.open(prefix + ".in", os.O_RDWR | os.O_NONBLOCK)
        self.out_fd = os.open(prefix + ".out", os.O_RDWR | os.O_NONBLOCK)
        self.buf = bytearray()
        self.all_text = []
        self.log_file = self.log_path.open("wb")

    def send(self, data):
        if isinstance(data, str):
            data = data.encode()
        os.write(self.in_fd, data)

    def pump(self, timeout):
        ready, _, _ = select.select([self.out_fd], [], [], timeout)
        if not ready:
            return False
        try:
            chunk = os.read(self.out_fd, 4096)
        except BlockingIOError:
            return False
        if not chunk:
            return False
        self.buf.extend(chunk)
        self.log_file.write(chunk)
        self.log_file.flush()
        return True

    def wait_for(self, needle, timeout):
        if isinstance(needle, str):
            needle = needle.encode()
        deadline = time.time() + timeout
        while time.time() < deadline:
            if needle in bytes(self.buf):
                idx = bytes(self.buf).index(needle) + len(needle)
                # keep only unconsumed tail
                del self.buf[:idx]
                return True
            self.pump(0.1)
        return False

    def wait_prompt(self, timeout):
        # xv6 sh prompt is "$ " after a command finishes.
        return self.wait_for(b"$ ", timeout)

    def drain(self, seconds):
        deadline = time.time() + seconds
        while time.time() < deadline:
            self.pump(0.1)

    def close(self):
        for fd in (self.in_fd, self.out_fd):
            try:
                os.close(fd)
            except OSError:
                pass
        self.log_file.close()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--xv6-dir", default="/tmp/xv6-xo024")
    parser.add_argument("--log", required=True)
    parser.add_argument("--serial-prefix", default="/tmp/xo024-ser")
    parser.add_argument("--boot-timeout", type=float, default=90.0)
    parser.add_argument("--cmd-timeout", type=float, default=60.0)
    parser.add_argument("--spin-chars", type=int, default=12)
    parser.add_argument("--spin-interval", type=float, default=0.05)
    args = parser.parse_args()

    xv6dir = Path(args.xv6_dir)
    log_path = Path(args.log)
    log_path.parent.mkdir(parents=True, exist_ok=True)

    serial = Serial(args.serial_prefix, log_path)
    qemu_cmd = [
        "qemu-system-riscv64",
        "-machine", "virt",
        "-bios", "none",
        "-kernel", "kernel/kernel",
        "-m", "128M",
        "-smp", "1",
        "-display", "none",
        "-serial", "pipe:" + args.serial_prefix,
        "-monitor", "none",
        "-global", "virtio-mmio.force-legacy=false",
        "-drive", "file=fs.img,if=none,format=raw,id=x0",
        "-device", "virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0",
    ]
    qemu_err = open("/tmp/xo024-qemu.err", "wb")
    proc = subprocess.Popen(
        qemu_cmd, cwd=str(xv6dir), stdout=qemu_err, stderr=subprocess.STDOUT
    )
    ok = True
    try:
        if not serial.wait_prompt(args.boot_timeout):
            print("driver: boot prompt timeout", file=sys.stderr)
            ok = False
        if ok:
            serial.send(b"ls\n")
            if not serial.wait_prompt(args.cmd_timeout):
                print("driver: ls timeout", file=sys.stderr)
                ok = False
        if ok:
            serial.send(b"cat README\n")
            if not serial.wait_prompt(args.cmd_timeout):
                print("driver: cat README timeout", file=sys.stderr)
                ok = False
        if ok:
            serial.send(b"trapstats\n")
            if not serial.wait_for(b"XO024_SPIN_BEGIN", args.cmd_timeout):
                print("driver: spin begin timeout", file=sys.stderr)
                ok = False
        if ok:
            # Send newline characters while the user program spins in U-mode.
            for _ in range(args.spin_chars):
                serial.send(b"\n")
                serial.drain(args.spin_interval)
            if not serial.wait_for(b"XO024_DONE", args.cmd_timeout):
                print("driver: trapstats done timeout", file=sys.stderr)
                ok = False
        if ok:
            if not serial.wait_prompt(args.cmd_timeout):
                print("driver: final prompt timeout", file=sys.stderr)
                ok = False
            # Let the shell finish draining the queued newlines before the last command.
            serial.drain(0.8)
            serial.send(b"echo xo024-session-end\n")
            serial.wait_prompt(args.cmd_timeout)
        serial.drain(0.5)
    finally:
        if proc.poll() is None:
            proc.send_signal(signal.SIGTERM)
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
        qemu_err.close()
        serial.close()
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
