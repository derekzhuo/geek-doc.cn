#!/usr/bin/env bash
# 公共计数与进程表快照函数，三个方案与 run.sh 共用

marker_count() {
  pgrep -f 'lc033-(hang|daemon)-sleep' | wc -l | tr -d ' '
}

snapshot() {
  local tag="$1"
  echo "--- ps snapshot: ${tag} ---"
  ps -eo pid,ppid,pgid,stat,cmd | grep -E 'PID|lc033-(hang|daemon)-sleep|fake_sim|hang_worker|daemon_worker' | grep -v grep
  echo "marker_processes=$(marker_count)"
}

# 实验安全网：每个用例收尾强制清场，保证不在机器上遗留作业
force_reap() {
  pkill -TERM -f 'lc033-(hang|daemon)-sleep' 2>/dev/null || true
  sleep 0.2
  pkill -KILL -f 'lc033-(hang|daemon)-sleep' 2>/dev/null || true
}
