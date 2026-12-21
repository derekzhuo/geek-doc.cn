#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

echo '$ bash scripts/run-all.sh'
echo "RUN_UTC=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "ARCH=$(uname -m) KERNEL=$(uname -r)"
grep '^PRETTY_NAME=' /etc/os-release
echo "CPU=$(grep -m1 '^model name' /proc/cpuinfo | cut -d: -f2- | sed 's/^ //')"
echo "CPUS=$(nproc)"
if [[ -r /sys/fs/cgroup/cpu.max ]]; then
  echo "CGROUP_CPU_MAX=$(cat /sys/fs/cgroup/cpu.max)"
fi
if [[ -r /sys/fs/cgroup/memory.max ]]; then
  echo "CGROUP_MEMORY_MAX=$(cat /sys/fs/cgroup/memory.max)"
fi

for tool in gcc make python3 valgrind; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "MISSING_TOOL=$tool" >&2
    echo "On Ubuntu 24.04: apt-get update && apt-get install -y --no-install-recommends gcc make python3 valgrind" >&2
    exit 2
  fi
done

echo "GCC=$(gcc --version | head -1)"
echo "MAKE=$(make --version | head -1)"
echo "PYTHON=$(python3 --version 2>&1)"
echo "VALGRIND=$(valgrind --version)"
dpkg-query -W -f='PACKAGE=${binary:Package} VERSION=${Version}\n' \
  valgrind gcc-13 libasan8 libc6 2>/dev/null || true
echo "WORKLOAD_N=${WORKLOAD_N:-2000000} ROUNDS=${ROUNDS:-7}"

make clean
make -j4 all
make test
make valgrind-test
python3 scripts/run_experiment.py \
  --n "${WORKLOAD_N:-2000000}" \
  --rounds "${ROUNDS:-7}"
