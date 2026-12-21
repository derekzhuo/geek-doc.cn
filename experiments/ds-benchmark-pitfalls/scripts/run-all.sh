#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

mkdir -p results/raw

echo "\$ bash scripts/run-all.sh"
echo "RUN_UTC $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
echo "UNAME $(uname -srm)"
echo "GCC $(gcc --version | head -n 1)"
echo "MAKE $(make --version | head -n 1)"
echo "NPROC $(nproc)"
if [[ -r /proc/cpuinfo ]]; then
  grep -m1 'model name' /proc/cpuinfo | sed 's/^[[:space:]]*//'
fi
if [[ -r /sys/fs/cgroup/cpu.max ]]; then
  echo "CGROUP_CPU_MAX $(cat /sys/fs/cgroup/cpu.max)"
fi
if [[ -r /sys/fs/cgroup/cpuset.cpus.effective ]]; then
  echo "CGROUP_CPUSET $(cat /sys/fs/cgroup/cpuset.cpus.effective)"
fi
if [[ -r /sys/fs/cgroup/memory.max ]]; then
  echo "CGROUP_MEMORY_MAX $(cat /sys/fs/cgroup/memory.max)"
fi
echo "CFLAGS -std=c17 -O2 -Wall -Wextra -Werror -Wpedantic"

make clean >/dev/null
make

echo "--- emitted benchmark functions (sum_dead absent means removed) ---"
nm -S --size-sort bench | grep -E 'sum_(dead|volatile|blackbox)' || true
echo "--- disassembly of array_sum / sum_blackbox (identical code folded) ---"
objdump -d bench | grep -A20 '<array_sum>' | head -n 24 || true

./bench results/raw

echo "RUN_COMPLETE"
