#!/usr/bin/env bash
# 假回归用例（超时路径）：sleep 10 被外层 timeout 2s 打断，
# timeout 的退出码 124 原样传播为用例退出码。
set -u
name=t10_timeout
mark() { echo "MARK ${name} $*"; }
mark "stdout line1 entering long sleep"
timeout 2s sleep 10
rc=$?
mark "timeout returned rc=${rc}"
if [[ -n "${RUN_TRACE:-}" ]]; then
    printf '%s\t%s\n' "${name}" "$(date -u +%Y-%m-%dT%H:%M:%S.%3NZ)" >> "${RUN_TRACE}"
fi
exit "${rc}"
