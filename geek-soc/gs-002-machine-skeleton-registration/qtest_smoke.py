#!/usr/bin/env python3
"""Check machine registration and a real qtest/QMP round trip.

Only Python's standard library is required.  A successful run proves that the
named machine exists, qtest accepts a command, QMP can enumerate the machine,
and QEMU exits with status 0 after a QMP quit.
"""

import argparse
import json
import os
import shlex
import socket
import subprocess
import sys
import tempfile
import time


class SmokeFailure(RuntimeError):
    pass


def run_capture(argv):
    proc = subprocess.run(argv, text=True, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, timeout=30)
    return proc.returncode, proc.stdout


def wait_until_socket(path, proc, stderr_holder, timeout=10.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            error_output = proc.stderr.read() if proc.stderr else ""
            stderr_holder.append(error_output)
            failure = SmokeFailure(
                f"QEMU exited before socket {os.path.basename(path)} was ready "
                f"(rc={proc.returncode})")
            failure.rc = proc.returncode
            failure.stderr = error_output
            raise failure
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        try:
            sock.connect(path)
            sock.settimeout(timeout)
            return sock
        except OSError:
            sock.close()
            time.sleep(0.02)
    raise SmokeFailure(f"timed out waiting for {path}")


def readline(sock_file):
    line = sock_file.readline()
    if not line:
        raise SmokeFailure("connection closed while waiting for a response")
    return line.decode("utf-8", errors="replace").rstrip("\n")


def qmp_call(sock_file, obj, echo=True):
    sock_file.write((json.dumps(obj) + "\n").encode())
    sock_file.flush()
    while True:
        line = readline(sock_file)
        if not line:
            continue
        message = json.loads(line)
        if "event" in message:
            if echo:
                print(f"[qmp] {line}")
            continue
        if "error" in message:
            raise SmokeFailure(f"QMP error: {message['error']}")
        if echo:
            print(f"[qmp] {line}")
        return message.get("return")


def qtest_exchange(sock_file):
    # qtest may emit informational lines such as "[I ...] OPENED".
    while True:
        line = readline(sock_file)
        print(f"[qtest] {line}")
        if line.startswith("OK") or line.startswith("FAIL"):
            response = line
            break
    if response != "OK little":
        raise SmokeFailure(f"unexpected endianness response: {response}")


def smoke_qtest(qemu, machine):
    stderr_holder = []
    with tempfile.TemporaryDirectory(prefix="gs002-qtest-") as tmp:
        qtest_path = os.path.join(tmp, "qtest.sock")
        qmp_path = os.path.join(tmp, "qmp.sock")
        argv = [
            qemu,
            "-no-user-config",
            "-nodefaults",
            "-machine", machine,
            "-accel", "qtest",
            "-display", "none",
            "-serial", "none",
            "-parallel", "none",
            "-monitor", "none",
            "-qtest", f"unix:{qtest_path},server=on,wait=off",
            "-qmp", f"unix:{qmp_path},server=on,wait=off",
        ]
        print("$ " + shlex.join(argv))
        proc = subprocess.Popen(argv, stdout=subprocess.DEVNULL,
                                stderr=subprocess.PIPE, text=True)
        qtest_sock = None
        qmp_sock = None
        try:
            qtest_sock = wait_until_socket(qtest_path, proc, stderr_holder)
            qtest_file = qtest_sock.makefile("rwb", buffering=0)
            qtest_file.write(b"endianness\n")
            qtest_file.flush()
            print("[qtest] > endianness")
            qtest_exchange(qtest_file)

            qmp_sock = wait_until_socket(qmp_path, proc, stderr_holder)
            qmp_file = qmp_sock.makefile("rwb", buffering=0)
            greeting = readline(qmp_file)
            print(f"[qmp] {greeting}")
            qmp_call(qmp_file, {"execute": "qmp_capabilities"})
            machines = qmp_call(qmp_file, {"execute": "query-machines"},
                                echo=False)
            matches = [item for item in machines if item.get("name") == machine]
            if not matches:
                raise SmokeFailure(f"QMP query-machines lacks {machine}")
            print("[qmp] " + json.dumps(matches[0], sort_keys=True))
            print(f"[PASS] QMP query-machines contains {machine}")

            qmp_call(qmp_file, {"execute": "quit"})
            rc = proc.wait(timeout=10)
            print(f"[exit] qemu rc={rc}")
            if rc != 0:
                stderr_holder.append(proc.stderr.read() if proc.stderr else "")
                raise SmokeFailure(f"expected exit code 0, got {rc}")
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait(timeout=5)
            if qtest_sock is not None:
                qtest_sock.close()
            if qmp_sock is not None:
                qmp_sock.close()
            if proc.stderr is not None:
                remaining = proc.stderr.read()
                if remaining:
                    stderr_holder.append(remaining)
            if stderr_holder:
                print("[qemu stderr]\n" + "\n".join(stderr_holder), end="")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--qemu", required=True,
                        help="path to qemu-system-riscv64")
    parser.add_argument("--machine", default="geek_soc64")
    parser.add_argument("--expected-version", default="11.1.2")
    args = parser.parse_args()

    print("GS-002 machine registration smoke test")
    print(f"[env] python={sys.version.split()[0]} machine={args.machine}")
    version_rc, version_out = run_capture([args.qemu, "--version"])
    print("$ " + shlex.join([args.qemu, "--version"]))
    print(version_out, end="")
    if version_rc != 0 or f"version {args.expected_version}" not in version_out:
        raise SmokeFailure(
            f"expected QEMU {args.expected_version}, rc={version_rc}")

    help_rc, help_out = run_capture([args.qemu, "-M", "help"])
    print("$ " + shlex.join([args.qemu, "-M", "help"]))
    matches = [line for line in help_out.splitlines()
               if line.split() and line.split()[0] == args.machine]
    if help_rc != 0:
        print(help_out, end="")
        raise SmokeFailure(f"-M help failed with rc={help_rc}")
    if not matches:
        print(f"[FAIL] {args.machine} is absent from -machine help")
        # Still attempt the real launch so the unregistered diagnostic and
        # process exit status are preserved in the red-test log.
        try:
            smoke_qtest(args.qemu, args.machine)
        except SmokeFailure as exc:
            diagnostic = getattr(exc, "stderr", "")
            if (getattr(exc, "rc", None) != 1
                    or "unsupported machine type" not in diagnostic
                    or f'"{args.machine}"' not in diagnostic):
                raise SmokeFailure(
                    "unexpected launch failure while checking an absent "
                    f"machine: {exc}") from exc
            print(f"[PASS] red launch: rc=1, unsupported {args.machine}")
        raise SmokeFailure("machine registration check failed")
    for line in matches:
        print(f"[PASS] help: {line}")

    smoke_qtest(args.qemu, args.machine)
    print(f"GS002_QTEST_PASS machine={args.machine} version={args.expected_version}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except SmokeFailure as exc:
        print(f"GS002_QTEST_FAIL {exc}")
        sys.exit(1)
