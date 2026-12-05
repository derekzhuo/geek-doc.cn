#!/usr/bin/env bash
# 方案 A：直接用 timeout 包假仿真器，不做任何进程组处理。
# timeout 只向直接子进程发信号，派生的 worker 会被 init 收养并残留。
set -u
dir="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
source "${dir}/lib.sh"
mode="${1:-hang}"
limit="${2:-2}"

echo "== A bare-timeout mode=${mode} limit=${limit}s =="
snapshot "A before"
start=${SECONDS}
timeout -s TERM "${limit}" "${dir}/fake_sim.sh" "${mode}"
rc=$?
wall=$((SECONDS - start))
sleep 0.3
echo "A rc=${rc} wall=${wall}s"
snapshot "A after"
echo "A_RESULT mode=${mode} rc=${rc} wall=${wall}s leftovers=$(marker_count)"
exit "${rc}"
