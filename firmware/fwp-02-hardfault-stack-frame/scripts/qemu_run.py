#!/usr/bin/env python3
"""Run a QEMU Cortex-M image until the firmware prints its completion marker."""

import argparse
import subprocess
import sys
import threading


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--qemu", default="qemu-system-arm")
    parser.add_argument("--machine", default="lm3s6965evb")
    parser.add_argument("--timeout", type=float, default=10.0)
    parser.add_argument("--marker", default="FWP_DONE")
    parser.add_argument("elf")
    args = parser.parse_args()

    cmd = [
        args.qemu,
        "-M",
        args.machine,
        "-nographic",
        "-kernel",
        args.elf,
    ]
    print("+ " + " ".join(cmd), flush=True)

    proc = subprocess.Popen(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    timer = threading.Timer(args.timeout, proc.kill)
    timer.start()

    saw_marker = False
    try:
        assert proc.stdout is not None
        for line in proc.stdout:
            sys.stdout.write(line)
            sys.stdout.flush()
            if args.marker in line:
                saw_marker = True
                break
    finally:
        timer.cancel()
        proc.kill()
        try:
            proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            pass

    if saw_marker:
        print("QEMU_RUN_RESULT=marker_seen", flush=True)
        return 0

    print("QEMU_RUN_RESULT=marker_missing", file=sys.stderr, flush=True)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
