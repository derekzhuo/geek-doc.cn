#!/usr/bin/env bash
# 方案 C：外部仍用 timeout 驱动，但内层脚本带 trap 负责整组清理。
# 对比点：同样是 timeout 到期，A 留孤儿、C 的 trap 把整组收干净。
set -u
dir="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
source "${dir}/lib.sh"
mode="${1:-hang}"
limit="${2:-2}"

echo "== C trap-cleanup mode=${mode} limit=${limit}s =="
snapshot "C before"
start=${SECONDS}
timeout -s TERM "${limit}" bash "${dir}/trap_inner.sh" "${mode}"
rc=$?
wall=$((SECONDS - start))
sleep 0.3
echo "C rc=${rc} wall=${wall}s"
snapshot "C after"
echo "C_RESULT mode=${mode} rc=${rc} wall=${wall}s leftovers=$(marker_count)"
exit "${rc}"
