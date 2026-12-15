#!/usr/bin/env bash
set -euo pipefail

log=${1:-results/benchmark.log}
printf '$ bash scripts/overview.sh %s\n' "$log"
awk '
NR <= 9 || /^test_workloads: all checks passed/ ||
/^SUMMARY case=constant n=(1024|1048576|2097152|8388608) / ||
/^SUMMARY case=binary n=(1024|8388608) / ||
/^SUMMARY case=linear n=(1024|8388608) / ||
/^SUMMARY case=quadratic n=(128|1024|4096) /
' "$log"
