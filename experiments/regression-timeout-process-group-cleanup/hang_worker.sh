#!/usr/bin/env bash
# 挂起型仿真子进程：exec -a 给进程一个独特名，方便进程表精确核验
set -u
secs="${1:-30}"
exec -a lc033-hang-sleep sleep "${secs}"
