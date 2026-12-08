#!/usr/bin/env bash
# 假回归用例（稳定失败路径）：固定以退出码 3 结束，模拟断言失败的测试。
set -u
name=t09_fail
mark() { echo "MARK ${name} $*"; }
mark "stdout line1 before assertion"
sleep 0.3
mark "stderr line2 assertion failed" >&2
mark "stdout line3 exiting 3"
if [[ -n "${RUN_TRACE:-}" ]]; then
    printf '%s\t%s\n' "${name}" "$(date -u +%Y-%m-%dT%H:%M:%S.%3NZ)" >> "${RUN_TRACE}"
fi
exit 3
