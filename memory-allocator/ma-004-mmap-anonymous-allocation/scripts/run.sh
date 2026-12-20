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
ldd --version | sed -n '1p'
printf 'page_size_bytes='
getconf PAGESIZE

make CC="${CC:-gcc}"

echo
echo "== 1: cold start (no warmup) big request"
./mmap_probe cold 204800

echo
echo "== 2: one-shot scan, each size in a fresh process after 16 B warmup"
for spec in \
  "64KiB 65536" \
  "128KiB 131072" \
  "131KiB 134144" \
  "135144B 135144" \
  "135152B 135152" \
  "200KiB 204800" \
  "256KiB 262144" \
  "1MiB 1048576" \
  "8MiB 8388608"
do
  set -- $spec
  echo "-- req=$1 ($2 bytes)"
  ./mmap_probe one "$2"
done

echo
echo "== 3: default dynamic threshold after freeing an mmapped chunk"
./mmap_probe dynamic 204800 262144

echo
echo "== 4: mallopt(M_MMAP_THRESHOLD, 307200) pinned threshold"
echo "-- req=204800 (below pinned threshold)"
./mmap_probe pinned 307200 204800
echo "-- req=327680 (above pinned threshold)"
./mmap_probe pinned 307200 327680

echo
echo "ALL_MMAP_PROBE_RUNS_PASSED"
