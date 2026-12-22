#!/usr/bin/env python3
import argparse
import queue
import shutil
import subprocess
import sys
import threading
import time


def reader_thread(process, lines):
    for line in process.stdout:
        lines.put(line)


def stop_process(process):
    if process.poll() is not None:
        return
    process.terminate()
    try:
        process.wait(timeout=2)
    except subprocess.TimeoutExpired:
        process.kill()
        process.wait()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--elf", required=True)
    parser.add_argument("--log", required=True)
    parser.add_argument("--status", required=True)
    parser.add_argument("--qemu", default="qemu-system-arm")
    parser.add_argument("--timeout", type=float, default=4.0)
    parser.add_argument("--trace-log")
    args = parser.parse_args()

    qemu = shutil.which(args.qemu) or args.qemu
    command = [
        qemu,
        "-M", "lm3s6965evb",
        "-nographic",
        "-monitor", "none",
        "-no-reboot",
        "-kernel", args.elf,
    ]
    if args.trace_log:
        command += ["-d", "int", "-D", args.trace_log]

    started = time.monotonic()
    process = subprocess.Popen(
        command,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    lines = queue.Queue()
    thread = threading.Thread(target=reader_thread, args=(process, lines), daemon=True)
    thread.start()

    marker = None
    exit_code = None
    with open(args.log, "w", encoding="utf-8") as output:
        while time.monotonic() - started < args.timeout:
            try:
                line = lines.get(timeout=0.1)
            except queue.Empty:
                if process.poll() is not None:
                    exit_code = process.returncode
                    break
                continue

            line = line.replace("\r\n", "\n").replace("\r", "\n")
            sys.stdout.write(line)
            sys.stdout.flush()
            output.write(line)
            output.flush()
            stripped = line.strip()
            if stripped in {"RUN_DONE", "HARDFAULT", "DEFAULT_HANDLER"}:
                marker = stripped
                break

        if marker is None and exit_code is None and process.poll() is not None:
            exit_code = process.returncode

        if marker is not None:
            stop_process(process)
            status = f"MARKER {marker}"
        elif exit_code is not None:
            status = f"QEMU_EXITED rc={exit_code}"
        else:
            stop_process(process)
            status = f"TIMEOUT {args.timeout:.1f}s"

    elapsed_ms = round((time.monotonic() - started) * 1000)
    with open(args.status, "w", encoding="utf-8") as status_file:
        status_file.write(f"{status}\nelapsed_ms={elapsed_ms}\n")
    print(f"HOST_QEMU_STATUS {status} elapsed_ms={elapsed_ms}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
