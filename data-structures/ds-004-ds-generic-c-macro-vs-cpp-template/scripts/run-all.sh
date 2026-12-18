#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo "COMMAND bash scripts/run-all.sh"
echo "EXPERIMENT ds-generic-c-macro-vs-cpp-template"
echo "START_UTC $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "SYSTEM $(. /etc/os-release && printf '%s %s' "$NAME" "$VERSION_ID")"
echo "KERNEL $(uname -r)"
echo "ARCH $(uname -m)"
echo "COMPILER_C $(gcc --version | sed -n '1p')"
echo "COMPILER_CXX $(g++ --version | sed -n '1p')"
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
make -j4 all
make test
bash scripts/type-safety.sh
python3 scripts/collect_sizes.py

mkdir -p results/raw
rm -f results/raw/*.csv

orders=(
  "macro void template"
  "void template macro"
  "template macro void"
)

for block in 1 2 3; do
  order="${orders[$((block - 1))]}"
  if (( block % 2 == 1 )); then
    scenarios=(single multi lto-single lto-multi)
  else
    scenarios=(lto-multi lto-single multi single)
  fi
  for scenario in "${scenarios[@]}"; do
    for impl in $order; do
      echo "BENCH_BEGIN scenario=$scenario impl=$impl block=$block rounds=7 ops=1000000"
      ./build/"$scenario"/bench-"$impl" --rounds 7 --ops 1000000 \
        --output "results/raw/${scenario}-${impl}-${block}.csv"
    done
  done
done

python3 scripts/analyze.py results/raw --results-dir results
sha256sum results/raw/*.csv results/summary.csv results/block-summary.csv \
  results/paired-ratios.csv results/sizes.csv \
  | sort -k2 > results/checksums.sha256
cat results/checksums.sha256
echo "END_UTC $(date -u +%Y-%m-%dT%H:%M:%SZ)"
