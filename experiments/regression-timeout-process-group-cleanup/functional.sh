#!/usr/bin/env bash
# 功能对照演示：三个方案依次跑 hang 作业，前后各打一次进程表，
# 直观展示裸 timeout 的孤儿残留与另外两种方案的整组回收。
set -u
dir="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
source "${dir}/lib.sh"

echo "### 0. 干净基线：当前 marker 进程数 = $(marker_count)"
echo

echo "\$ bash run_bare_timeout.sh hang 2"
bash "${dir}/run_bare_timeout.sh" hang 2
echo
echo "### A 方案结束后残留 $(marker_count) 个 marker 进程，安全网清场"
force_reap
sleep 0.3
echo "### 清场后 marker 进程数 = $(marker_count)"
echo

echo "\$ bash run_pgroup.sh hang 2"
bash "${dir}/run_pgroup.sh" hang 2
echo
echo "### B 方案回收了组内 worker，setsid helper 仍残留 $(marker_count) 个，安全网清场"
force_reap
sleep 0.3
echo

echo "\$ bash run_trap.sh hang 2"
bash "${dir}/run_trap.sh" hang 2
echo

echo "\$ bash run_bare_timeout.sh fast 2"
bash "${dir}/run_bare_timeout.sh" fast 2
echo

echo "### 终态 marker 进程数 = $(marker_count)（要求为 0）"
