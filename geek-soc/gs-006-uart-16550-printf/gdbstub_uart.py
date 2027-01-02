#!/usr/bin/env python3
"""GS-006 gdbstub evidence: breakpoint on uart_putc proves the UART data path.

Starts QEMU with -gdb tcp::1234 -S, drives riscv64-elf-gdb in batch mode:
break on uart_putc, continue, inspect a0 (the character) and the LSR
register memory, continue to a later hit, then report.  Exit 0 on success.
"""
import argparse
import os
import shlex
import socket
import subprocess
import sys
import tempfile
import time

GDB_SCRIPT = """target remote {qemu_gdb}
break uart_putc
break tprintf
continue
info registers a0
x/1xb 0x101005
continue
info registers a0
continue
bt
detach
quit
"""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--qemu", required=True)
    ap.add_argument("--firmware", required=True)
    args = ap.parse_args()

    with tempfile.TemporaryDirectory(prefix="gs006gdb-") as tmp:
        gdb_socket = "127.0.0.1:1234"
        argv = [
            args.qemu,
            "-no-user-config", "-nodefaults",
            "-machine", "geek_soc64", "-m", "128M", "-accel", "tcg",
            "-display", "none", "-monitor", "none", "-serial", "none",
            "-bios", args.firmware,
            "-gdb", f"tcp::1234", "-S",
        ]
        print("$ " + shlex.join(
            a.replace(os.path.expanduser("~"), "$HOME") for a in argv))
        proc = subprocess.Popen(argv, stdout=subprocess.DEVNULL,
                                stderr=subprocess.PIPE, text=True)
        try:
            deadline = time.monotonic() + 10
            while time.monotonic() < deadline:
                if proc.poll() is not None:
                    raise RuntimeError("qemu exited: " + (proc.stderr.read() or ""))
                try:
                    probe = socket.create_connection(("127.0.0.1", 1234),
                                                     timeout=1)
                    probe.close()
                    break
                except OSError:
                    time.sleep(0.05)
            else:
                raise RuntimeError("gdbstub did not start listening on 1234")

            script_path = os.path.join(tmp, "gdb.cmds")
            with open(script_path, "w") as f:
                f.write(GDB_SCRIPT.format(qemu_gdb=gdb_socket))
            gdb_argv = ["riscv64-elf-gdb", "-batch", "-x", script_path,
                        args.firmware]
            print("$ " + shlex.join(gdb_argv))
            r = subprocess.run(gdb_argv, capture_output=True, text=True,
                               timeout=60)
            print(r.stdout)
            if r.stderr.strip():
                print("[gdb stderr] " + r.stderr.strip()[:500])

            text = r.stdout
            checks = [
                ("in uart_putc ()" in text, "hit uart_putc"),
                ("in tprintf ()" in text, "hit tprintf (caller side)"),
                ("a0             0x47" in text,
                 "a0 holds 'G' at the uart_putc breakpoint"),
                ("0x101005" in text, "LSR memory inspected"),
            ]
            ok = all(c for c, _ in checks)
            for c, msg in checks:
                print(f"[{'PASS' if c else 'FAIL'}] {msg}")
            if not ok:
                print("GS006_GDB_FAIL breakpoint evidence incomplete")
                return 1
            print("GS006_GDB_OK uart_putc breakpoint path verified")
            return 0
        finally:
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()


if __name__ == "__main__":
    sys.exit(main())
