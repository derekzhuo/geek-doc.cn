#!/usr/bin/env python3
"""Verify geek_soc64 reset state, BIOS loading, RAM, and firmware execution.

The qtest socket provides physical-memory access.  TCG executes the guest,
and QMP/HMP supplies the real PC before and after execution.  This is not a
qtest-accelerator CPU stepping test.
"""

import argparse
import json
import os
import re
import shlex
import socket
import struct
import subprocess
import sys
import tempfile
import time

ROM_BASE = 0x1000
ROM_RESET_JR = 0x1014
ROM_ENTRY_DATA = 0x1018
RAM_BASE = 0x80000000
MARKER_ADDR = 0x80010000
BOOT_MAGIC = 0x004B4F3330305347


class BootFailure(RuntimeError):
    pass


def readline(sock_file):
    line = sock_file.readline()
    if not line:
        raise BootFailure("connection closed while waiting for a response")
    return line.decode("utf-8", errors="replace").rstrip("\n")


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
                raise BootFailure(f"qtest command failed: {command}: {line}")

    def readl(self, addr):
        response = self.command(f"readl {addr:#x}")
        return int(response.split()[1], 16)

    def readq(self, addr):
        response = self.command(f"readq {addr:#x}")
        return int(response.split()[1], 16)

    def writeq(self, addr, value):
        self.command(f"writeq {addr:#x} {value:#x}")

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
                raise BootFailure(f"QMP {execute} failed: {obj['error']}")
            if execute != "human-monitor-command":
                print(f"[qmp] {execute}: {json.dumps(obj.get('return'), sort_keys=True)}")
            return obj.get("return")

    def registers(self):
        text = self.call("human-monitor-command",
                         {"command-line": "info registers"})
        print("[hmp] info registers (selected lines)")
        selected = []
        for line in text.splitlines():
            if re.match(r"^(CPU#|priv\s|pc\s|mhartid\s|mstatus\s|mtvec\s)", line.strip()):
                selected.append(line)
                print(line)
        match = re.search(r"(?m)^\s*pc\s+([0-9a-fA-F]+)\s*$", text)
        if not match:
            raise BootFailure(f"PC not found in register output:\n{text}")
        return int(match.group(1), 16), text

    def close(self):
        self.file.close()
        self.sock.close()


def wait_for_socket(path, proc, timeout=10.0):
    deadline = time.monotonic() + timeout
    last_error = None
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            stderr = proc.stderr.read() if proc.stderr else ""
            raise BootFailure(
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
    raise BootFailure(f"timed out waiting for {path}: {last_error}")


def clean_text(text):
    return text.replace(os.path.expanduser("~"), "$HOME")


def run_version_check(qemu, expected_version):
    proc = subprocess.run([qemu, "--version"], text=True,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          timeout=30, check=False)
    output = proc.stdout
    print("$ " + clean_text(shlex.join([qemu, "--version"])))
    print(clean_text(output), end="")
    if proc.returncode != 0 or f"version {expected_version}" not in output:
        raise BootFailure(f"expected QEMU {expected_version}, rc={proc.returncode}")


def expected_entry_word(path, entry):
    """Return eight file bytes mapped at entry for raw binaries or ELF64."""
    with open(path, "rb") as fh:
        data = fh.read()
    if not data.startswith(b"\x7fELF"):
        if len(data) < 8:
            raise BootFailure("firmware must contain at least eight bytes")
        return struct.unpack("<Q", data[:8])[0]

    if data[4] != 2 or data[5] != 1:
        raise BootFailure("only little-endian ELF64 firmware is supported")
    header = struct.unpack_from("<16sHHIQQQIHHHHHH", data, 0)
    e_entry, e_phoff = header[4], header[5]
    e_phentsize, e_phnum = header[9], header[10]
    if e_entry != entry:
        raise BootFailure(f"ELF entry {e_entry:#x} != expected {entry:#x}")
    for index in range(e_phnum):
        offset = e_phoff + index * e_phentsize
        phdr = struct.unpack_from("<IIQQQQQQ", data, offset)
        p_type, p_offset = phdr[0], phdr[2]
        p_vaddr, p_filesz = phdr[3], phdr[5]
        if p_type != 1:
            continue
        if p_vaddr <= entry and entry + 8 <= p_vaddr + p_filesz:
            file_offset = p_offset + entry - p_vaddr
            return struct.unpack_from("<Q", data, file_offset)[0]
    raise BootFailure(f"no PT_LOAD segment contains ELF entry {entry:#x}")


def wait_for_marker(qtest, timeout=5.0):
    deadline = time.monotonic() + timeout
    last_value = None
    while time.monotonic() < deadline:
        last_value = qtest.readq(MARKER_ADDR)
        if last_value == BOOT_MAGIC:
            return
        time.sleep(0.02)
    raise BootFailure(
        f"firmware marker did not become {BOOT_MAGIC:#x}; last={last_value:#x}")


def run_boot_test(qemu, firmware, expected_entry, memory_size, bios_none=False):
    with tempfile.TemporaryDirectory(prefix="gs003-qtest-") as tmp:
        qtest_path = os.path.join(tmp, "qtest.sock")
        qmp_path = os.path.join(tmp, "qmp.sock")
        argv = [
            qemu,
            "-no-user-config",
            "-nodefaults",
            "-machine", "geek_soc64",
            "-m", memory_size,
            "-accel", "tcg",
            "-S",
            "-display", "none",
            "-serial", "none",
            "-parallel", "none",
            "-monitor", "none",
            "-bios", "none" if bios_none else firmware,
            "-qtest", f"unix:{qtest_path},server=on,wait=off",
            "-qmp", f"unix:{qmp_path},server=on,wait=off",
        ]
        display_argv = []
        for arg in argv:
            arg = arg.replace(os.path.expanduser("~"), "$HOME")
            if firmware is not None:
                arg = arg.replace(firmware, "$FIRMWARE")
            if arg.startswith("unix:"):
                arg = re.sub(r"unix:.*/(qtest|qmp)\.sock", r"unix:/tmp/gs003/\1.sock", arg)
            display_argv.append(arg)
        print("$ " + shlex.join(display_argv))

        proc = subprocess.Popen(argv, stdout=subprocess.DEVNULL,
                                stderr=subprocess.PIPE, text=True)
        qtest = None
        qmp = None
        qemu_rc = None
        try:
            qmp = Qmp(qmp_path, proc)
            cpus = qmp.call("query-cpus-fast")
            print(f"[qmp] CPU count={len(cpus)}")
            if len(cpus) != 1:
                raise BootFailure(f"expected one CPU before memory checks, got {len(cpus)}")
            print("[PASS] one CPU exists before memory checks")

            qtest = Qtest(qtest_path, proc)
            qtest.command("endianness")

            reset_pc, _ = qmp.registers()
            print(f"[reset] pc={reset_pc:#018x}")
            if reset_pc != ROM_BASE:
                raise BootFailure(f"reset PC expected {ROM_BASE:#x}, got {reset_pc:#x}")
            print(f"[PASS] reset PC is {ROM_BASE:#x}")

            reset_auipc = qtest.readl(ROM_BASE)
            reset_jr = qtest.readl(ROM_RESET_JR)
            reset_entry = qtest.readq(ROM_ENTRY_DATA)
            if reset_auipc != 0x00000297:
                raise BootFailure(f"unexpected ROM first instruction {reset_auipc:#x}")
            if reset_jr != 0x00028067:
                raise BootFailure(f"unexpected ROM jump instruction {reset_jr:#x}")
            if reset_entry != expected_entry:
                raise BootFailure(
                    f"ROM entry data expected {expected_entry:#x}, got {reset_entry:#x}")
            print(f"[PASS] ROM reset vector branches to {reset_entry:#x}")

            if not bios_none:
                expected_word = expected_entry_word(firmware, expected_entry)
                firmware_word = qtest.readq(expected_entry)
                if firmware_word != expected_word:
                    raise BootFailure(
                        f"firmware word at {expected_entry:#x}: expected "
                        f"{expected_word:#x}, got {firmware_word:#x}")
                print(f"[PASS] BIOS first word at {expected_entry:#x} matches file")

            scratch = 0xA5A55A5A01234567
            qtest.writeq(MARKER_ADDR, scratch)
            if qtest.readq(MARKER_ADDR) != scratch:
                raise BootFailure("RAM marker scratch location did not read back pattern")
            qtest.writeq(MARKER_ADDR, 0)
            print(f"[PASS] RAM at {MARKER_ADDR:#x} is writable through qtest")

            if bios_none:
                print("[PASS] -bios none skips firmware loading; execution not attempted")
            else:
                qmp.call("cont")
                wait_for_marker(qtest)
                hartid = qtest.readq(MARKER_ADDR + 8)
                sampled_pc = qtest.readq(MARKER_ADDR + 16)
                print(f"[guest] marker={qtest.readq(MARKER_ADDR):#018x}")
                print(f"[guest] mhartid={hartid} auipc_pc={sampled_pc:#018x}")
                if hartid != 0:
                    raise BootFailure(f"expected hart ID 0, got {hartid}")
                if sampled_pc != expected_entry:
                    raise BootFailure(
                        f"first-instruction PC sample expected {expected_entry:#x}, "
                        f"got {sampled_pc:#x}")
                print("[PASS] bare firmware executed its first instruction and wrote RAM")

            qmp.call("stop")
            stopped_pc, _ = qmp.registers()
            if not bios_none:
                if not (expected_entry <= stopped_pc < expected_entry + 0x1000):
                    raise BootFailure(
                        f"stopped PC {stopped_pc:#x} is outside the firmware page")
                print(f"[PASS] stopped PC={stopped_pc:#x} remains in firmware")

            qmp.call("quit")
            qemu_rc = proc.wait(timeout=10)
            print(f"[exit] qemu rc={qemu_rc}")
            if qemu_rc != 0:
                raise BootFailure(f"expected QEMU exit code 0, got {qemu_rc}")
        except Exception:
            if qmp is not None and proc.poll() is None:
                try:
                    qmp.call("stop")
                    pc, _ = qmp.registers()
                    print(f"[diagnostic] stopped pc={pc:#x}")
                except Exception:
                    pass
            raise
        finally:
            if proc.poll() is None:
                if qmp is not None:
                    try:
                        qmp.call("quit")
                        proc.wait(timeout=5)
                    except Exception:
                        pass
            if proc.poll() is None:
                proc.kill()
                proc.wait(timeout=5)
            if qtest is not None:
                qtest.close()
            if qmp is not None:
                qmp.close()
            if proc.stderr is not None:
                remaining = proc.stderr.read()
                if remaining:
                    remaining = remaining.replace(os.path.expanduser("~"), "$HOME")
                    print("[qemu stderr]\n" + remaining, end="")

    mode = "none" if bios_none else "firmware"
    print(f"GS003_BOOT_PASS mode={mode} entry={expected_entry:#x} "
          f"reset_pc={ROM_BASE:#x} marker={BOOT_MAGIC:#x}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--qemu", required=True)
    parser.add_argument("--firmware")
    parser.add_argument("--bios-none", action="store_true")
    parser.add_argument("--expected-entry", required=True,
                        type=lambda value: int(value, 0))
    parser.add_argument("--expected-version", default="11.1.2")
    parser.add_argument("--memory-size", default="128M")
    args = parser.parse_args()
    if args.bios_none == bool(args.firmware):
        parser.error("choose exactly one of --firmware and --bios-none")

    print("GS-003 CPU/RAM/ROM initialization test")
    print(f"[env] python={sys.version.split()[0]}")
    run_version_check(args.qemu, args.expected_version)
    firmware = None if args.bios_none else os.path.abspath(args.firmware)
    run_boot_test(args.qemu, firmware, args.expected_entry,
                  args.memory_size, args.bios_none)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except BootFailure as exc:
        print(f"GS003_BOOT_FAIL {exc}")
        sys.exit(1)
