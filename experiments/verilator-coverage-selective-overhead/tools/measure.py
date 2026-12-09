#!/usr/bin/env python3
"""单次运行一个子进程，报告墙钟、User/System CPU 与峰值 RSS。

镜像里没有 GNU time，RSS 用 resource.getrusage(RUSAGE_CHILDREN) 取；
本脚本每次只派生一个子进程，因此读数就是该子进程的 ru_maxrss（Linux 单位 KB）。
"""
import resource
import subprocess
import sys
import time


def main() -> int:
    cmd = sys.argv[1:]
    if not cmd:
        print("usage: measure.py <command> [args...]", file=sys.stderr)
        return 2
    t0 = time.perf_counter()
    proc = subprocess.run(cmd)
    wall = time.perf_counter() - t0
    ru = resource.getrusage(resource.RUSAGE_CHILDREN)
    print(
        f"MEASURE wall={wall:.6f} user={ru.ru_utime:.6f} "
        f"sys={ru.ru_stime:.6f} maxrss_kb={ru.ru_maxrss} rc={proc.returncode}"
    )
    return proc.returncode


if __name__ == "__main__":
    sys.exit(main())
