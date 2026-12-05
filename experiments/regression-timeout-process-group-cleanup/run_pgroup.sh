#!/usr/bin/env bash
# 方案 B：setsid 把作业放进独立进程组，看门狗到期后对负 PGID 整组发信号，
# TERM 宽限 1 秒仍存活再 KILL 兜底。runner 自己 wait 拿退出码。
set -u
dir="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
source "${dir}/lib.sh"
mode="${1:-hang}"
limit="${2:-2}"

echo "== B process-group mode=${mode} limit=${limit}s =="
snapshot "B before"
start=${SECONDS}

setsid "${dir}/fake_sim.sh" "${mode}" &
pid=$!
echo "B job pid=${pid} (setsid 后 pid 即新进程组 pgid)"

(
  sleep "${limit}"
  kill -TERM "-${pid}" 2>/dev/null
  sleep 1
  kill -KILL "-${pid}" 2>/dev/null
) &
watchdog=$!

wait "${pid}"
rc=$?
kill "${watchdog}" 2>/dev/null || true
wait "${watchdog}" 2>/dev/null || true
wall=$((SECONDS - start))
sleep 0.3
echo "B rc=${rc} wall=${wall}s"
snapshot "B after"
echo "B_RESULT mode=${mode} rc=${rc} wall=${wall}s leftovers=$(marker_count)"
exit "${rc}"
