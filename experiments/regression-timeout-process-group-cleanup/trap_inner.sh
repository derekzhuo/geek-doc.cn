#!/usr/bin/env bash
# 方案 C 的内层：runner 注册 TERM trap，收到外部 timeout 的信号后，
# 先按进程树递归回收（先子后父，连 setsid 逃逸的 helper 也覆盖），
# 再对作业进程组补一发整组信号，最后按信号语义退出。
set -u
dir="$(cd "$(dirname "$0")" && pwd)"
mode="${1:-hang}"

setsid "${dir}/fake_sim.sh" "${mode}" &
pid=$!
echo "[trap-inner] job pid=${pid} pgid=${pid}"

kill_tree() {
  local target="$1"
  local child
  for child in $(pgrep -P "${target}"); do
    kill_tree "${child}"
  done
  kill -TERM "${target}" 2>/dev/null || true
}

cleanup() {
  echo "[trap-inner] TERM received, reaping tree rooted at ${pid}"
  kill_tree "${pid}"
  sleep 0.5
  # 树回收后对整组补 KILL 兜底，处理 ignore TERM 的顽固进程
  pkill -KILL -f 'lc033-(hang|daemon)-sleep' 2>/dev/null || true
  kill -KILL "-${pid}" 2>/dev/null || true
  exit 143
}
trap cleanup TERM

wait "${pid}"
rc=$?
trap - TERM
exit "${rc}"
