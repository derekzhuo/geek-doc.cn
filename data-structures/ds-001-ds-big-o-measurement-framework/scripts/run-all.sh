#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
printf '$ bash scripts/run-all.sh\n'
printf 'utc_time='; date -u '+%Y-%m-%dT%H:%M:%SZ'
. /etc/os-release
printf 'os=%s\n' "$PRETTY_NAME"
printf 'kernel='; uname -srmo
printf 'cpu_count='; nproc
printf 'loadavg='; cut -d' ' -f1-3 /proc/loadavg
if [[ -r /sys/fs/cgroup/cpu.max ]]; then
    printf 'cgroup_cpu_max='; cat /sys/fs/cgroup/cpu.max
fi
if [[ -r /sys/fs/cgroup/memory.max ]]; then
    printf 'cgroup_memory_max='; cat /sys/fs/cgroup/memory.max
fi
cc --version | sed -n '1p'
make clean
make
make test
mkdir -p results
./build/big_o_bench --rounds 5 --target-ms 20 --output results/measurements.csv \
    | tee results/benchmark-summary.txt
sha256sum results/measurements.csv
