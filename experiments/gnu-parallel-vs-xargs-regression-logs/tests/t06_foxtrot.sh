#!/usr/bin/env bash
# 假回归用例（成功路径）：多行 stdout/stderr 输出 + 固定 sleep，
# 让并行执行时不同用例的标记行在共享终端上自然交错。
set -u
name=t06_foxtrot
mark() { echo "MARK ${name} $*"; }
mark "stdout line1 start"
sleep 0.6
mark "stderr line2" >&2
sleep 0.3
mark "stdout line3 done"
if [[ -n "${RUN_TRACE:-}" ]]; then
    printf "%s\t%s\n" "${name}" "$(date -u +%Y-%m-%dT%H:%M:%S.%3NZ)" >> "${RUN_TRACE}"
fi
exit 0
