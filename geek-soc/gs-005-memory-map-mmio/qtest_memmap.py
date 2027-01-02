#!/usr/bin/env python3
"""GS-005 memory-map assertions for geek_soc64 via qtest + QMP/HMP.

Checks, in order:
  1. structure: `info mtree` (via QMP human-monitor-command) must show
     geek-soc64.mmio-window at 0x100000-0x10ffff (gs005-mmio-window.patch);
  2. filler semantics: a qtest write into the window filler at 0x101000 must log
     "unimplemented device write" with `-d unimp` (mapped-but-unimplemented);
  3. unmapped control: a write to 0x20000000 must stay silent (no unimp log);
  4. finisher: readl 0x100000 == 0;
  5. boot ROM: readl 0x1000 == 0x297 (auipc t0, 0x0 reset-vector word);
  6. RAM roundtrip at 0x80000000;
  7. unmapped reads return 0 through qtest (documented QEMU 11.1.2 behavior).

--expect-window is the green mode (asserts 1 and 2); without it the script
records pre-patch behavior as the red-test baseline.

Exit code 0 = all PASS, 1 = first failure.
"""
import argparse
import os
import re
import shlex
import socket
import subprocess
import sys
import tempfile
import time


class TestFailure(RuntimeError):
    pass


def wait_for_socket(path, proc, timeout=10.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            raise TestFailure(f"QEMU exited before {path} ready: {proc.stderr.read() or ''}")
        try:
            sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            sock.connect(path)
            return sock
        except OSError:
            time.sleep(0.02)
    raise TestFailure(f"timed out waiting for {path}")


class Qtest:
    def __init__(self, path, proc):
        self.sock = wait_for_socket(path, proc)
        self.sock.settimeout(10.0)
        self.file = self.sock.makefile("rwb", buffering=0)

    def cmd(self, command):
        self.file.write((command + "\n").encode())
        self.file.flush()
        line = self.file.readline().decode().strip()
        print(f"[qtest] {line}")
        if line.startswith("FAIL") or line.startswith("ERR"):
            raise TestFailure(f"qtest command failed: {command}: {line}")
        return line

    def readl(self, addr):
        return int(self.cmd(f"readl {addr:#x}").split()[1], 16)


class Qmp:
    def __init__(self, path, proc):
        self.sock = wait_for_socket(path, proc)
        self.sock.settimeout(10.0)
        self.file = self.sock.makefile("rwb", buffering=0)
        self.file.readline()  # greeting
        self.call("qmp_capabilities")

    def call(self, execute, arguments=None):
        message = {"execute": execute}
        if arguments is not None:
            message["arguments"] = arguments
        self.file.write((json.dumps(message) + "\n").encode())
        self.file.flush()
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            line = self.file.readline()
            if not line:
                raise TestFailure(f"QMP closed during {execute}")
            obj = json.loads(line)
            if "event" in obj:
                continue
            if "error" in obj:
                raise TestFailure(f"QMP {execute} failed: {obj['error']}")
            return obj.get("return")
        raise TestFailure(f"QMP {execute} timed out")

    def hmp(self, command_line):
        return self.call("human-monitor-command",
                         {"command-line": command_line})


import json  # noqa: E402  (used by Qmp above)


def run_checks(qemu, expect_window, tmp):
    qtest_path = os.path.join(tmp, "qtest.sock")
    qmp_path = os.path.join(tmp, "qmp.sock")
    argv = [
        qemu,
        "-no-user-config", "-nodefaults",
        "-machine", "geek_soc64", "-m", "128M", "-accel", "tcg", "-S",
        "-display", "none", "-serial", "none", "-monitor", "none",
        "-bios", "none",
        "-d", "unimp",
        "-qtest", f"unix:{qtest_path},server=on,wait=off",
        "-qmp", f"unix:{qmp_path},server=on,wait=off",
    ]
    print("$ " + shlex.join(a.replace(os.path.expanduser("~"), "$HOME") for a in argv))
    proc = subprocess.Popen(argv, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                            text=True)
    unimp_lines = []
    try:
        qmp = Qmp(qmp_path, proc)
        qs = Qtest(qtest_path, proc)
        qs.cmd("endianness")

        def check(cond, msg):
            print(f"[{'PASS' if cond else 'FAIL'}] {msg}")
            if not cond:
                raise TestFailure(msg)

        # --- structure: info mtree via QMP HMP proxy ---
        tree = qmp.hmp("info mtree")
        for line in tree.splitlines():
            if ("geek-soc64" in line or "riscv.sifive.test" in line
                    or "geek-soc64.ram" in line):
                print("[mtree] " + line.strip())
        m = re.search(
            r"([0-9a-f]{16})-([0-9a-f]{16})\s+.*geek-soc64\.mmio-window", tree)
        print("[mtree] geek-soc64.mmio-window: " + ("found" if m else "MISSING"))
        if expect_window:
            check(m is not None,
                  "info mtree shows geek-soc64.mmio-window (structure evidence)")
            if m:
                print(f"[mtree] {m.group(1)}-{m.group(2)}")
                check(int(m.group(1), 16) == 0x100000
                      and int(m.group(2), 16) == 0x10ffff,
                      "mmio-window covers 0x100000-0x10ffff")
            check(re.search(r"\(prio 1, i/o\): riscv\.sifive\.test", tree)
                  is not None,
                  "finisher mapped over the filler at higher priority (prio 1)")
            check(re.search(r"\(prio 0, i/o\): geek-soc64\.mmio-window-filler",
                            tree) is not None,
                  "filler covers the whole window at priority 0")
            check(re.search(r"([0-9a-f]{16})-([0-9a-f]{16}) \(prio 0, ram\): "
                            r"geek-soc64\.ram", tree) is not None,
                  "RAM region visible in mtree")

        # --- filler vs unmapped semantics ---
        qs.cmd("writel 0x101000 0x0000000a")
        qs.cmd("writel 0x20000000 0x0000000a")

        # --- finisher / ROM / RAM behavior ---
        for cmd, want, note in [
            ("readl 0x100000", 0x0, "sifive test finisher read is 0"),
            ("readl 0x1000", 0x297, "boot ROM reset-vector word (auipc)"),
            ("readl 0x20000000", 0x0, "unmapped read returns 0 via qtest"),
            ("readl 0x88000000", 0x0, "past-RAM-end read returns 0 via qtest"),
        ]:
            check(qs.readl(int(cmd.split()[1], 16)) == want,
                  f"{cmd} == {want:#x} ({note})")

        qs.cmd("writel 0x80000000 0xdeadbeef")
        check(qs.readl(0x80000000) == 0xDEADBEEF, "RAM roundtrip 0xdeadbeef")

        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill(); proc.wait(timeout=5)
        err = proc.stderr.read() or ""
        for line in err.splitlines():
            if "unimplemented device" in line.lower():
                unimp_lines.append(line.strip())

        if expect_window:
            check(any("write" in l.lower() for l in unimp_lines),
                  "0x101000 write logged as unimplemented device write "
                  "(mapped-but-unimplemented)")
            check(not any("0x20000000" in l for l in unimp_lines),
                  "0x20000000 write stays silent (unmapped has no device to log)")
        else:
            check(not any("0x101000" in l for l in unimp_lines),
                  "pre-patch: 0x101000 write is silent, no unimp device exists")
        if unimp_lines:
            print("[qemu -d unimp] unimplemented-device lines:")
            for line in unimp_lines:
                print("  " + line)
        return True
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--qemu", required=True)
    ap.add_argument("--expect-window", action="store_true",
                    help="assert the GS-005 mmio-window structure (green mode)")
    args = ap.parse_args()
    with tempfile.TemporaryDirectory(prefix="gs005-") as tmp:
        try:
            run_checks(args.qemu, expect_window=args.expect_window, tmp=tmp)
        except TestFailure as exc:
            print(f"GS005_MAP_FAIL {exc}")
            return 1
    print("GS005_MAP_PASS memory map assertions hold")
    return 0


if __name__ == "__main__":
    sys.exit(main())
