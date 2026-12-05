#!/usr/bin/env python3
"""轻量计时包装器：输出与 GNU time -v 同名的四项指标，供 run.sh 解析。"""
import resource
import subprocess
import sys
import time

t0 = time.time()
proc = subprocess.run(sys.argv[1:])
wall = time.time() - t0
usage = resource.getrusage(resource.RUSAGE_CHILDREN)

sys.stderr.write(
    f"Elapsed (wall) clock time (h:mm:ss or m:ss): {wall:.2f}\n"
    f"User time (seconds): {usage.ru_utime:.2f}\n"
    f"System time (seconds): {usage.ru_stime:.2f}\n"
    f"Maximum resident set size (kbytes): {usage.ru_maxrss}\n"
)
sys.exit(proc.returncode)
