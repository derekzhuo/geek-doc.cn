#!/usr/bin/env python3
import argparse
import shutil
import subprocess
import sys


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--elf", required=True)
    parser.add_argument("--log", required=True)
    parser.add_argument("--qemu", default="qemu-system-arm")
    parser.add_argument("--timeout", type=float, default=8.0)
    args = parser.parse_args()

    qemu = shutil.which(args.qemu) or args.qemu
    command = [
        qemu,
        "-M",
        "lm3s6965evb",
        "-nographic",
        "-monitor",
        "none",
        "-kernel",
        args.elf,
    ]
    process = subprocess.Popen(
        command,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )

    marker = None
    with open(args.log, "w", encoding="utf-8") as output:
        try:
            for line in process.stdout:
                line = line.replace("\r\n", "\n").replace("\r", "\n")
                sys.stdout.write(line)
                output.write(line)
                output.flush()
                stripped = line.strip()
                if stripped == "RUN_DONE":
                    marker = "RUN_DONE"
                    break
                if stripped == "HARDFAULT":
                    marker = "HARDFAULT"
                    break
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()

    if marker is None:
        print("HOST_ERROR: QEMU produced no completion marker", file=sys.stderr)
        return 1

    print(f"HOST_QEMU_STOPPED marker={marker}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
