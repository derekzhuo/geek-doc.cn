#!/usr/bin/env bash
# 逃逸型子进程：经 setsid 进入独立会话，脱离调用方的进程组。
# 对应真实场景：仿真器派生的 license 守护进程、日志搬运进程等自建会话的 helper。
set -u
secs="${1:-30}"
exec -a lc033-daemon-sleep sleep "${secs}"
