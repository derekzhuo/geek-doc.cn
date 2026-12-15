#!/usr/bin/env bash
set -euo pipefail
log="${1:?usage: overview.sh results/benchmark.log}"
printf '$ bash scripts/run-all.sh\n'
awk '
/^(START_UTC|SYSTEM|KERNEL|ARCH|COMPILER|CPU_VISIBLE|LOAD_BEFORE|CGROUP_CPU_MAX|CGROUP_MEMORY_MAX|PERF_STATUS|PASS)/ { print }
/^CLOCK_RESOLUTION_NS=/ && !clock_printed { print; clock_printed=1 }
/^MEMORY/ && /n=10000000/ { print }
/^LAYOUT/ && /n=10000000/ { print }
/^SUMMARY/ && (/n=10000 / || /n=10000000 /) { print }
/^CHECKSUM/ && /n=10000000/ { print }
' "$log"
