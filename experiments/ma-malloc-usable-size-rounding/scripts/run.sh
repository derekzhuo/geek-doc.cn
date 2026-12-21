#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

printf '$ bash scripts/run.sh\n'
printf 'date_utc='
date -u '+%Y-%m-%dT%H:%M:%SZ'
printf 'kernel='
uname -srmo
if [[ -r /etc/os-release ]]; then
  # shellcheck disable=SC1091
  source /etc/os-release
  printf 'os=%s\n' "${PRETTY_NAME:-unknown}"
fi
printf 'gcc_version='
gcc -dumpfullversion -dumpversion
printf 'glibc_version='
ldd --version | head -1
printf 'page_size_bytes='
getconf PAGESIZE

make CC="${CC:-gcc}"

echo
echo "== dense scan: every request size from 1 through 4096 bytes"
mkdir -p results
./usable_size_scan scan results/size-scan.csv

echo
echo "== fresh-process spot check at 100 bytes"
./usable_size_scan 100

echo
echo "ALL_USABLE_SIZE_CHECKS_PASSED"
