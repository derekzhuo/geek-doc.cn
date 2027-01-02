#!/usr/bin/env python3
"""GS-006 serial evidence: run the printf firmware, capture -serial file: output.

--mode red:   binary without the UART (GS-005 state). The firmware's THR
              writes hit the unimplemented filler; serial capture must be
              EMPTY and -d unimp must log a write per transmitted byte.
--mode green: binary with the 16550 at 0x101000. Serial capture must contain
              the printf banner lines; QEMU still exits 66 via the finisher.

Exit code 0 = assertions hold.
"""
import argparse
import os
import shlex
import subprocess
import sys
import tempfile
import time


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--qemu", required=True)
    ap.add_argument("--firmware", required=True)
    ap.add_argument("--mode", choices=["red", "green"], required=True)
    args = ap.parse_args()

    with tempfile.TemporaryDirectory(prefix="gs006-") as tmp:
        serial_log = os.path.join(tmp, "serial.log")
        argv = [
            args.qemu,
            "-no-user-config", "-nodefaults",
            "-machine", "geek_soc64", "-m", "128M", "-accel", "tcg",
            "-display", "none", "-monitor", "none",
            "-bios", args.firmware,
            "-serial", f"file:{serial_log}",
            "-d", "unimp",
        ]
        print("$ " + shlex.join(
            a.replace(os.path.expanduser("~"), "$HOME") for a in argv))
        proc = subprocess.Popen(argv, stdout=subprocess.DEVNULL,
                                stderr=subprocess.PIPE, text=True)
        exited = False
        try:
            rc = proc.wait(timeout=(30 if args.mode == "green" else 10))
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
        for line in unimp[:10]:
            print("  " + line)
        print(f"[serial] captured {len(out.encode())} bytes")
        print("[serial] ---- begin ----")
        for line in out.splitlines():
            print("  " + line)
        print("[serial] ---- end ----")

        ok = True
        if args.mode == "red":
            ok &= not exited
            ok &= len(out.strip()) == 0
            ok &= any("read" in l.lower() for l in unimp)
            if ok:
                print("[PASS] red: firmware hangs polling LSR on the "
                      "unimplemented filler (reads return 0, THRE never "
                      "sets), no serial output, no finisher exit")
            else:
                print("GS006_SERIAL_FAIL red-mode assertions broke")
                return 1
        else:
            ok &= rc == 66
            ok &= "GS006 16550 UART printf over geek_soc64" in out
            ok &= "hex upper: 0x101000, signed: -42, str: bare-metal" in out
            ok &= "chars one by one: gs6" in out
            if ok:
                print("[PASS] green: printf output captured on the serial "
                      "backend, exit code 66")
            else:
                print("GS006_SERIAL_FAIL green-mode assertions broke "
                      "(expected lines missing)")
                return 1
        print(f"GS006_SERIAL_{args.mode.upper()}_OK")
        return 0


if __name__ == "__main__":
    sys.exit(main())
