#!/usr/bin/env python3
"""Run vvp with a hard wall-clock bound; return 124 only on timeout."""
import pathlib
import subprocess
import sys

if len(sys.argv) != 4:
    raise SystemExit("usage: bounded_vvp.py TIMEOUT_SECONDS VVP_IMAGE OUTPUT_LOG")

timeout_s = float(sys.argv[1])
image = sys.argv[2]
log_path = pathlib.Path(sys.argv[3])
try:
    result = subprocess.run(
        ["vvp", image], capture_output=True, text=True, timeout=timeout_s, check=False
    )
except subprocess.TimeoutExpired as exc:
    stdout = exc.stdout or ""
    stderr = exc.stderr or ""
    if isinstance(stdout, bytes):
        stdout = stdout.decode(errors="replace")
    if isinstance(stderr, bytes):
        stderr = stderr.decode(errors="replace")
    log_path.write_text(stdout + stderr)
    print(f"BOUNDED_TIMEOUT image={pathlib.Path(image).name} limit_seconds={timeout_s:.1f}")
    raise SystemExit(124)

log_path.write_text(result.stdout + result.stderr)
sys.stdout.write(result.stdout)
sys.stderr.write(result.stderr)
raise SystemExit(result.returncode)
