#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo "COMMAND bash scripts/run-all.sh"
echo "EXPERIMENT ds-cache-locality-array-vs-linked"
echo "START_UTC $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "SYSTEM $(. /etc/os-release && printf '%s %s' "$NAME" "$VERSION_ID")"
echo "KERNEL $(uname -r)"
echo "ARCH $(uname -m)"
echo "COMPILER $(gcc --version | sed -n '1p')"
echo "MAKE $(make --version | sed -n '1p')"
echo "CPU_VISIBLE $(nproc)"
echo "LOAD_BEFORE $(cat /proc/loadavg)"
echo "CGROUP_CPU_MAX $(cat /sys/fs/cgroup/cpu.max 2>/dev/null || echo unavailable)"
echo "CGROUP_MEMORY_MAX $(cat /sys/fs/cgroup/memory.max 2>/dev/null || echo unavailable)"
if command -v perf >/dev/null 2>&1; then
  echo "PERF_BIN $(command -v perf)"
  perf stat -e cache-misses,cache-references true 2>&1 || \
    echo "PERF_STATUS unavailable permission_or_pmu_error"
else
  echo "PERF_STATUS unavailable reason=perf_not_installed"
fi

make clean
make all
make test

mkdir -p results/raw
rm -f results/raw/*.csv

sizes=(10000 100000 1000000 10000000)
orders=(
  "array heap pool shuffled"
  "pool shuffled array heap"
  "heap pool shuffled array"
  "shuffled array heap pool"
)

for index in "${!sizes[@]}"; do
  n="${sizes[$index]}"
  echo "SCALE_BEGIN n=$n order=${orders[$index]}"
  for mode in ${orders[$index]}; do
    ./build/cache_bench --mode "$mode" --n "$n" --rounds 5 \
      --seed 20261216 --output "results/raw/${mode}-${n}.csv"
  done
  echo "SCALE_END n=$n"
done

sha256sum results/raw/*.csv | sort -k2 > results/checksums.sha256
cat results/checksums.sha256
echo "END_UTC $(date -u +%Y-%m-%dT%H:%M:%SZ)"
