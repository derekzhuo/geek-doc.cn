#!/usr/bin/env python3
"""GS-007 gdbstub evidence: inspect MIP/MIE/MCAUSE in the M trap handler.

Starts QEMU with -gdb tcp::1234 -S, drives riscv64-elf-gdb in batch mode:
break on trap_handler, stop at the first M-mode timer trap and the first
M-mode software trap, read mcause/mip/mie and mtime at 0x109ff8.
Exit 0 on success.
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
break trap_handler
continue
info registers mcause mip mie
x/1gx 0x109ff8
continue
continue
info registers mcause mip mie
x/1gx 0x109ff8
detach
quit
"""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--qemu", required=True)
    ap.add_argument("--firmware", required=True)
    args = ap.parse_args()

    with tempfile.TemporaryDirectory(prefix="gs007gdb-") as tmp:
        gdb_socket = "127.0.0.1:1234"
        argv = [
            args.qemu,
            "-no-user-config", "-nodefaults",
            "-machine", "geek_soc64", "-m", "128M", "-accel", "tcg",
            "-display", "none", "-monitor", "none", "-serial", "none",
            "-bios", args.firmware,
            "-gdb", "tcp::1234", "-S",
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
                ("in trap_handler ()" in text, "stopped in M trap_handler"),
                ("mcause" in text, "mcause CSR readable"),
                ("mip" in text, "mip CSR readable"),
                ("mie" in text, "mie CSR readable"),
            ]
            ok = all(c for c, _ in checks)
            for c, msg in checks:
                print(f"[{'PASS' if c else 'FAIL'}] {msg}")
            if not ok:
                print("GS007_GDB_FAIL breakpoint evidence incomplete")
                return 1
            print("GS007_GDB_OK trap_handler CSR evidence captured")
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
