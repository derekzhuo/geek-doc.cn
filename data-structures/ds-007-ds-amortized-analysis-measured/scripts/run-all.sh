#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo "COMMAND bash scripts/run-all.sh"
echo "EXPERIMENT ds-amortized-analysis-measured"
echo "START_UTC $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "SYSTEM $(. /etc/os-release && printf '%s %s' "$NAME" "$VERSION_ID")"
echo "KERNEL $(uname -r)"
echo "ARCH $(uname -m)"
echo "CPU_MODEL $(grep -m1 '^model name' /proc/cpuinfo | cut -d: -f2- | sed 's/^ //')"
echo "COMPILER $(gcc --version | sed -n '1p')"
echo "MAKE $(make --version | sed -n '1p')"
echo "CPU_VISIBLE $(nproc)"
echo "LOAD_BEFORE $(cat /proc/loadavg)"
echo "CGROUP_CPU_MAX $(cat /sys/fs/cgroup/cpu.max 2>/dev/null || echo unavailable)"
echo "CGROUP_MEMORY_MAX $(cat /sys/fs/cgroup/memory.max 2>/dev/null || echo unavailable)"
if command -v perf >/dev/null 2>&1; then
  echo "PERF_BIN $(command -v perf)"
else
  echo "PERF_STATUS unavailable reason=perf_not_installed"
fi

make clean
make all
make test
make sanitize
echo "SANITIZE_ALL_PASS address,undefined"

mkdir -p results/raw
rm -f results/raw/*.csv

./build/amortized_bench --timer-only --rounds 7 \
  --timer-csv results/raw/timer.csv

./build/amortized_bench --n 1048576 --rounds 1 \
  --rounds-csv results/raw/warmup.csv >/dev/null

for n in 1000 4000 16000 64000 256000 1000000; do
  ./build/amortized_bench --n "$n" --rounds 7 \
    --rounds-csv "results/raw/batch-${n}.csv"
done

./build/amortized_bench --n 50000 --rounds 7 \
  --rounds-csv results/raw/timeline-rounds.csv \
  --timeline-csv results/timeline.csv \
  --expansions-csv results/expansions.csv

sha256sum results/raw/*.csv results/timeline.csv results/expansions.csv \
  | sort -k2 > results/checksums.sha256
echo "CHECKSUMS $(wc -l < results/checksums.sha256) files"
echo "END_UTC $(date -u +%Y-%m-%dT%H:%M:%SZ)"
