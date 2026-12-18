#!/usr/bin/env bash
set -euo pipefail
log="${1:?usage: overview.sh results/benchmark.log}"
printf '$ bash scripts/run-all.sh\n'
awk '
/^(START_UTC|SYSTEM|KERNEL|ARCH|COMPILER_C|COMPILER_CXX|MAKE|CPU_VISIBLE|LOAD_BEFORE|CGROUP_CPU_MAX|CGROUP_MEMORY_MAX|PERF_STATUS|TYPE_SAFETY)/ { print }
/^PASS all correctness/ { print }
/^SIZE kind=object/ { print }
/^RESULT/ { print }
' "$log"
