#!/usr/bin/env python3
"""GS-008 PLIC claim/complete evidence: run the bare-metal UART RX IRQ firmware.

--mode red:   QEMU without PLIC (GS-007 state). PLIC MMIO reads hit the
              unimplemented filler, no M-mode external interrupt ever arrives,
              the firmware prints GS008_PLIC_FAIL + GS008_PLIC_RED_OK, exit 66.
--mode green: QEMU with SiFive PLIC on IRQ 3. Host injects one character on
              the 16550 chardev; firmware claims IRQ 3, reads RBR, completes.
--mode cross: same PLIC, three characters into a firmware built with
              EXPECTED_RX=3, verifying repeated claim/complete cycles.

Exit code 0 = assertions hold.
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


def free_port():
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def wait_for_marker(path, marker, timeout=20.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            with open(path, "rb") as f:
                if marker.encode() in f.read():
                    return True
        except FileNotFoundError:
            pass
        time.sleep(0.02)
    return False


def sanitize(text, tmp, qemu):
    text = text.replace(tmp, "$TMP")
    text = text.replace(qemu, "$QEMU")
    text = text.replace(os.path.expanduser("~"), "$HOME")
    return text


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--qemu", required=True)
    ap.add_argument("--firmware", default="build/firmware.bin")
    ap.add_argument("--mode", choices=["red", "green", "cross"], required=True)
    ap.add_argument("--extra", default="", help="extra QEMU args")
    args = ap.parse_args()

    qemu = os.path.abspath(args.qemu)
    firmware = args.firmware
    if args.mode == "cross" and firmware == "build/firmware.bin":
        firmware = "build/firmware-cross.bin"

    print(f"$ python3 run_plic.py --qemu $QEMU --firmware {firmware} "
          f"--mode {args.mode}")
    with tempfile.TemporaryDirectory(prefix="gs008-") as tmp:
        serial_log = os.path.join(tmp, "serial.log")
        port = free_port()
        chardev = (f"socket,id=gs008uart,host=127.0.0.1,port={port},"
                   f"server=on,wait=off,logfile={serial_log}")
        argv = [
            qemu,
            "-no-user-config", "-nodefaults",
            "-machine", "geek_soc64", "-m", "128M", "-accel", "tcg",
            "-display", "none", "-monitor", "none",
            "-bios", firmware,
            "-chardev", chardev,
            "-serial", "chardev:gs008uart",
            "-d", "unimp",
        ]
        if args.extra:
            argv += shlex.split(args.extra)

        proc = subprocess.Popen(argv, stdout=subprocess.DEVNULL,
                                stderr=subprocess.PIPE, text=True)
        armed = wait_for_marker(serial_log, "GS008_ARMED", timeout=20.0)
        if not armed:
            # Let QEMU finish so we can report whatever it actually printed.
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()

        if args.mode == "green":
            payload = b"G"
        elif args.mode == "cross":
            payload = b"GS8"
        else:
            payload = b""

        if payload and armed and proc.poll() is None:
            with socket.create_connection(("127.0.0.1", port), timeout=5) as s:
                s.sendall(payload)
                time.sleep(0.05)

        exited = False
        try:
            rc = proc.wait(timeout=60)
            exited = True
        except subprocess.TimeoutExpired:
            proc.kill()
            try:
                proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                pass
            rc = None
        err = proc.stderr.read() or ""
        unimp = [l.strip() for l in err.splitlines()
                 if "unimplemented device" in l.lower()]
        try:
            out = open(serial_log, "rb").read().decode("utf-8", errors="replace")
        except FileNotFoundError:
            out = ""

        print(f"[qemu] exit_code={rc if exited else 'did not exit (killed after timeout)'}")
        print(f"[qemu] unimplemented-device lines: {len(unimp)}")
        for line in unimp[:6]:
            print("  " + sanitize(line.strip(), tmp, qemu))
        print(f"[serial] captured {len(out.encode())} bytes")
        print("[serial] ---- begin ----")
        for line in out.splitlines():
            print("  " + line)
        print("[serial] ---- end ----")

        if args.mode == "red":
            ok = (rc == 66
                  and "GS008_PLIC_FAIL no_external_trap" in out
                  and "GS008_PLIC_RED_OK" in out
                  and len(unimp) >= 4)
            if not ok:
                print("GS008_PLIC_FAIL red-mode assertions broke")
                return 1
            print("[PASS] red: PLIC MMIO reads fall through to filler, "
                  f"claim=0, no mcause=0x800000000000000b, unimp={len(unimp)}, "
                  "exit_code=66")
            print("GS008_PLIC_RED_OK")
            return 0

        m = re.search(r"GS008_PLIC_PASS ext_traps=(\d+) claim=(\d+) "
                      r"repeat=(\d+) first_ch=(\d+)", out)
        traps = int(m.group(1)) if m else 0
        claim = int(m.group(2)) if m else 0
        repeat = int(m.group(3)) if m else -1
        expected = 1 if args.mode == "green" else 3
        ok = (rc == 66
              and "GS008_PLIC_PASS" in out
              and traps == expected
              and claim == 3
              and repeat == 0
              and "mcause=0x800000000000000b" in out
              and len(unimp) == 0)
        if not ok:
            print(f"GS008_PLIC_FAIL green-mode assertions broke "
                  f"(traps={traps}, claim={claim}, repeat={repeat}, "
                  f"unimp={len(unimp)}, rc={rc})")
            return 1
        print(f"[PASS] {args.mode}: ext_traps={traps}, claim={claim}, "
              f"repeat={repeat}, mcause=0x800000000000000b, "
              f"unimp={len(unimp)}, exit_code=66")
        print("GS008_PLIC_GREEN_OK")
        return 0


if __name__ == "__main__":
    sys.exit(main())
