#!/usr/bin/env python3
"""Verify geek_soc64 bare-metal exit through the SiFive Test Finisher.

qtest reads the RAM marker written by the firmware; QMP starts the CPU; the
QEMU process exit code is asserted against the magic code embedded in the
finisher write.  This is not a qtest-accelerator CPU stepping test.
"""

import argparse
import json
import os
import re
import shlex
import socket
import subprocess
import sys
import tempfile
import time

TEST_BASE = 0x100000
MARKER_ADDR = 0x80010000
BOOT_MAGIC = 0x004B4F3430305347


class ExitTestFailure(RuntimeError):
    pass


def readline(sock_file):
    line = sock_file.readline()
    if not line:
        raise ExitTestFailure("connection closed while waiting for a response")
    return line.decode("utf-8", errors="replace").rstrip("\n")


def wait_for_socket(path, proc, timeout=10.0):
    deadline = time.monotonic() + timeout
    last_error = None
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            stderr = proc.stderr.read() if proc.stderr else ""
            raise ExitTestFailure(
                f"QEMU exited before {os.path.basename(path)} was ready "
                f"(rc={proc.returncode}): {stderr}")
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        try:
            sock.connect(path)
            return sock
        except OSError as exc:
            last_error = exc
            sock.close()
            time.sleep(0.02)
    raise ExitTestFailure(f"timed out waiting for {path}: {last_error}")


class Qtest:
    def __init__(self, path, proc):
        self.sock = wait_for_socket(path, proc)
        self.sock.settimeout(10.0)
        self.file = self.sock.makefile("rwb", buffering=0)

    def command(self, command):
        self.file.write((command + "\n").encode())
        self.file.flush()
        while True:
            line = readline(self.file)
            print(f"[qtest] {line}")
            if line.startswith("OK"):
                return line
            if line.startswith("FAIL") or line.startswith("ERR"):
                raise ExitTestFailure(f"qtest command failed: {command}: {line}")

    def readl(self, addr):
        return int(self.command(f"readl {addr:#x}").split()[1], 16)

    def readq(self, addr):
        return int(self.command(f"readq {addr:#x}").split()[1], 16)

    def close(self):
        self.file.close()
        self.sock.close()


class Qmp:
    def __init__(self, path, proc):
        self.sock = wait_for_socket(path, proc)
        self.sock.settimeout(10.0)
        self.file = self.sock.makefile("rwb", buffering=0)
        greeting = readline(self.file)
        print(f"[qmp] {greeting}")
        self.call("qmp_capabilities")

    def call(self, execute, arguments=None):
        message = {"execute": execute}
        if arguments is not None:
            message["arguments"] = arguments
        self.file.write((json.dumps(message) + "\n").encode())
        self.file.flush()
        while True:
            line = readline(self.file)
            obj = json.loads(line)
            if "event" in obj:
                continue
            if "error" in obj:
                raise ExitTestFailure(f"QMP {execute} failed: {obj['error']}")
            print(f"[qmp] {execute}: {json.dumps(obj.get('return'), sort_keys=True)}")
            return obj.get("return")

    def close(self):
        self.file.close()
        self.sock.close()


def clean_text(text):
    return text.replace(os.path.expanduser("~"), "$HOME")


def run_exit_test(qemu, firmware, expected_code, expected_status, timeout=20.0):
    with tempfile.TemporaryDirectory(prefix="gs004-qtest-") as tmp:
        qtest_path = os.path.join(tmp, "qtest.sock")
        qmp_path = os.path.join(tmp, "qmp.sock")
        argv = [
            qemu,
            "-no-user-config", "-nodefaults",
            "-machine", "geek_soc64",
            "-m", "128M",
            "-accel", "tcg",
            "-S",
            "-display", "none",
            "-serial", "none",
            "-parallel", "none",
            "-monitor", "none",
            "-bios", firmware,
            "-qtest", f"unix:{qtest_path},server=on,wait=off",
            "-qmp", f"unix:{qmp_path},server=on,wait=off",
        ]
        display_argv = []
        for arg in argv:
            arg = clean_text(arg)
            if firmware is not None:
                arg = arg.replace(firmware, "$FIRMWARE")
            if arg.startswith("unix:"):
                arg = re.sub(r"unix:.*/(qtest|qmp)\.sock", r"unix:/tmp/gs004/\1.sock", arg)
            display_argv.append(arg)
        print("$ " + shlex.join(display_argv))

        proc = subprocess.Popen(argv, stdout=subprocess.DEVNULL,
                                stderr=subprocess.PIPE, text=True)
        qtest = None
        qmp = None
        try:
            qmp = Qmp(qmp_path, proc)
            cpus = qmp.call("query-cpus-fast")
            if len(cpus) != 1:
                raise ExitTestFailure(f"expected one CPU, got {len(cpus)}")
            print("[PASS] one CPU exists before execution")

            qtest = Qtest(qtest_path, proc)
            qtest.command("endianness")
            finisher_word = qtest.readl(TEST_BASE)
            print(f"[qtest] probe addr={TEST_BASE:#x} val={finisher_word:#x} "
                  "(sifive_test_read always returns 0; shutdown is the real evidence)")

            qmp.call("cont")
            deadline = time.monotonic() + timeout
            marker_seen = False
            marker = None
            while time.monotonic() < deadline:
                if proc.poll() is not None:
                    break
                try:
                    magic = qtest.readq(MARKER_ADDR)
                    if magic == BOOT_MAGIC:
                        marker_seen = True
                        # A patched finisher shuts QEMU down immediately, so the
                        # qtest socket may close before the following two reads.
                        try:
                            marker = (
                                qtest.readq(MARKER_ADDR + 8),
                                qtest.readq(MARKER_ADDR + 16),
                            )
                        except (ExitTestFailure, OSError):
                            pass
                        break
                except (ExitTestFailure, OSError):
                    break
                time.sleep(0.02)
            if not marker_seen:
                raise ExitTestFailure("firmware RAM marker did not appear before shutdown")
            print("[PASS] RAM marker proves bare-metal firmware executed")
            if marker is not None:
                code_in_ram, status_in_ram = marker
                print(f"[guest] marker exit_code={code_in_ram} status={status_in_ram:#06x}")
                if code_in_ram != expected_code or status_in_ram != expected_status:
                    raise ExitTestFailure(
                        f"marker mismatch: got ({code_in_ram}, {status_in_ram:#x}), "
                        f"expected ({expected_code}, {expected_status:#x})")
                print("[PASS] RAM marker matches the finisher write")

            try:
                rc = proc.wait(timeout=timeout)
            except subprocess.TimeoutExpired:
                proc.terminate()
                proc.wait(timeout=5)
                raise ExitTestFailure("QEMU did not shut down after finisher write")
            stderr = proc.stderr.read() if proc.stderr else ""
            print(f"[qemu] exit_code={rc}")
            if stderr.strip():
                print("[qemu] stderr:\n" + clean_text(stderr.strip()))
            if rc != expected_code:
                raise ExitTestFailure(
                    f"QEMU exit code {rc} != expected {expected_code}")
            print(f"[PASS] finisher yielded QEMU exit code {rc}")
            print(f"GS004_EXIT_PASS code={rc} status={expected_status:#06x}")
            return rc
        finally:
            if qmp is not None:
                try:
                    qmp.close()
                except OSError:
                    pass
            if qtest is not None:
                try:
                    qtest.close()
                except OSError:
                    pass
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait(timeout=5)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--qemu", required=True)
    parser.add_argument("--firmware", required=True)
    parser.add_argument("--expected-code", type=int, default=66)
    parser.add_argument("--expected-status", type=lambda x: int(x, 0), default=0x5555)
    args = parser.parse_args()
    try:
        run_exit_test(args.qemu, args.firmware,
                      args.expected_code, args.expected_status)
    except ExitTestFailure as exc:
        print(f"GS004_EXIT_FAIL {exc}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
