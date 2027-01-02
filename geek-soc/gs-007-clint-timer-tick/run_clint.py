#!/usr/bin/env python3
"""GS-007 CLINT tick evidence: run the bare-metal timer/softirq firmware.

--mode red:   binary without the CLINT (GS-006 state). Reads of mtime at
              0x109ff8 hit the unimplemented filler and always return 0;
              the firmware prints GS007_TICK_FAIL mtime_not_advancing.
--mode green: binary with ACLINT MTIMER + MSWI. mtime advances, mtimecmp
              triggers M-mode timer interrupts (MIP.MTIP) and msip=1
              triggers an M-mode software interrupt (MIP.MSIP).

Exit code 0 = assertions hold.
"""
import argparse
import os
import re
import shlex
import subprocess
import sys
import tempfile


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--qemu", required=True)
    ap.add_argument("--firmware", required=True)
    ap.add_argument("--mode", choices=["red", "green"], required=True)
    ap.add_argument("--extra", default="",
                    help="extra QEMU args, e.g. '-icount shift=0'")
    args = ap.parse_args()

    with tempfile.TemporaryDirectory(prefix="gs007-") as tmp:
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
        if args.extra:
            argv += shlex.split(args.extra)
        print("$ " + shlex.join(
            a.replace(os.path.expanduser("~"), "$HOME") for a in argv))
        proc = subprocess.Popen(argv, stdout=subprocess.DEVNULL,
                                stderr=subprocess.PIPE, text=True)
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
            print("  " + line)
        print(f"[serial] captured {len(out.encode())} bytes")
        print("[serial] ---- begin ----")
        for line in out.splitlines():
            print("  " + line)
        print("[serial] ---- end ----")

        if args.mode == "red":
            ok = (rc == 66
                  and "GS007_TICK_FAIL mtime_not_advancing" in out
                  and len(unimp) >= 2)
            if not ok:
                print("GS007_TICK_FAIL red-mode assertions broke "
                      "(expected mtime_not_advancing + filler reads)")
                return 1
            print("[PASS] red: mtime reads return 0 on the unimplemented "
                  "filler; no CLINT tick, no timer/soft interrupt")
            print("GS007_TICK_RED_OK")
            return 0

        m = re.search(r"tick t0=(\d+) t1=(\d+) t2=(\d+) delta=(\d+)", out)
        delta = int(m.group(4)) if m else 0
        timer_traps = len(re.findall(r"TRAP timer .*mcause=0x8000000000000007 "
                                     r"mip=0x80", out))
        soft_traps = len(re.findall(r"TRAP soft  .*mcause=0x8000000000000003 "
                                    r"mip=0x8", out))
        ok = (rc == 66
              and delta > 0
              and timer_traps >= 2
              and soft_traps >= 1
              and "GS007_TICK_PASS" in out
              and "GS007_TICK_FAIL" not in out)
        if not ok:
            print("GS007_TICK_FAIL green-mode assertions broke "
                  f"(delta={delta}, timer_traps={timer_traps}, "
                  f"soft_traps={soft_traps}, rc={rc})")
            return 1
        print(f"[PASS] green: mtime delta={delta} ticks, "
              f"timer_traps={timer_traps} (MIP.MTIP=0x80), "
              f"soft_traps={soft_traps} (MIP.MSIP=0x8), exit_code=66")
        print("GS007_TICK_GREEN_OK")
        return 0


if __name__ == "__main__":
    sys.exit(main())
