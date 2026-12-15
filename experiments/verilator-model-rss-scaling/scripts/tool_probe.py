#!/usr/bin/env python3
"""Run a GCC subprogram and record its direct-child wait4 peak RSS.

The file is reached through symlinks named cc1plus, as, collect2 and ld.
It intentionally measures the real compiler/linker process, not g++ or make.
"""
import csv
import fcntl
import os
import resource
import sys
import time

TOOL = os.path.basename(sys.argv[0])
ENV_KEY = "REAL_" + TOOL.upper().replace("+", "P")
REAL_TOOL = os.environ.get(ENV_KEY, "")
if not REAL_TOOL:
    print(f"tool_probe: missing {ENV_KEY}", file=sys.stderr)
    sys.exit(127)

started = time.monotonic()
pid = os.fork()
if pid == 0:
    try:
        os.execv(REAL_TOOL, [REAL_TOOL, *sys.argv[1:]])
    except OSError as exc:
        print(f"tool_probe: exec {REAL_TOOL}: {exc}", file=sys.stderr)
        os._exit(127)

while True:
    try:
        waited_pid, status, usage = os.wait4(pid, 0)
        break
    except InterruptedError:
        continue

wall_s = time.monotonic() - started
if os.WIFEXITED(status):
    exit_code = os.WEXITSTATUS(status)
elif os.WIFSIGNALED(status):
    exit_code = 128 + os.WTERMSIG(status)
else:
    exit_code = 1

csv_path = os.environ.get("PROBE_CSV", "")
if csv_path:
    subject = ""
    if TOOL == "cc1plus":
        for arg in reversed(sys.argv[1:]):
            if arg.endswith((".cpp", ".cc", ".ii", ".c")):
                subject = os.path.basename(arg)
                break
    elif TOOL in {"ld", "collect2"} and "-o" in sys.argv[1:]:
        try:
            subject = os.path.basename(sys.argv[sys.argv.index("-o") + 1])
        except IndexError:
            subject = ""
    row = {
        "n": os.environ.get("PROBE_N", ""),
        "round": os.environ.get("PROBE_ROUND", ""),
        "tool": TOOL,
        "subject": subject,
        "exit_code": exit_code,
        "wall_s": f"{wall_s:.6f}",
        "maxrss_kb": str(usage.ru_maxrss),
    }
    try:
        new_file = not os.path.exists(csv_path)
        with open(csv_path, "a", newline="", encoding="utf-8") as handle:
            fcntl.flock(handle.fileno(), fcntl.LOCK_EX)
            writer = csv.DictWriter(handle, fieldnames=list(row))
            if new_file:
                writer.writeheader()
            writer.writerow(row)
            handle.flush()
            fcntl.flock(handle.fileno(), fcntl.LOCK_UN)
    except OSError as exc:
        print(f"tool_probe: cannot write {csv_path}: {exc}", file=sys.stderr)
        exit_code = 127

sys.exit(exit_code)
