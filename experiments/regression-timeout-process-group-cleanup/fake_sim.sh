#!/usr/bin/env bash
# 假仿真器：派生两个挂起 worker 后自己 wait。
#   1) hang_worker   普通子进程，继承作业的进程组；
#   2) daemon_worker 经 setsid 进入独立会话，模拟逃逸出进程组的守护型 helper。
# hang 模式：两个 worker 睡 30 秒，父进程挂起，模拟超时不返回的回归作业。
# fast 模式：worker 0.3 秒退出，父进程正常收尾，验证清理逻辑不会误杀正常作业。
set -u
mode="${1:-hang}"
dir="$(cd "$(dirname "$0")" && pwd)"

if [[ "${mode}" == "fast" ]]; then
  worker_secs=0.3
else
  worker_secs=30
fi

"${dir}/hang_worker.sh" "${worker_secs}" &
hang_pid=$!
setsid "${dir}/daemon_worker.sh" "${worker_secs}" &
daemon_pid=$!
pgid=$(ps -o pgid= -p $$ | tr -d ' ')
echo "[fake_sim] pid=$$ pgid=${pgid} hang_pid=${hang_pid} daemon_pid=${daemon_pid} mode=${mode}"

if [[ "${mode}" == "fast" ]]; then
  wait
  echo "[fake_sim] all workers finished, normal exit"
  exit 0
fi

wait
