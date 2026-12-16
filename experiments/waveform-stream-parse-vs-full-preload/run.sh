#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
OUT="${1:-results/reproduced}"
ROUNDS="${2:-5}"
printf '$ bash run.sh %s %s\n' "$OUT" "$ROUNDS"

make
WORK="$(mktemp -d "${TMPDIR:-/tmp}/wavequery-run.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
FILE="$WORK/main.wstream"
./wavequery generate "$FILE" --ticks 250000 --signals 32
python3 scripts/run_matrix.py \
  --binary "$ROOT/wavequery" --file "$FILE" --rounds "$ROUNDS" --out "$OUT"

{
  printf 'date_utc='; date -u '+%Y-%m-%dT%H:%M:%SZ'
  printf 'kernel='; uname -srm
  . /etc/os-release
  printf 'os=%s %s\n' "$ID" "$VERSION_ID"
  g++ --version | head -1
  python3 --version
  printf 'nproc='; nproc
  grep Cpus_allowed_list /proc/self/status
  grep MemTotal /proc/meminfo
  if [[ -r /sys/fs/cgroup/cpu.max ]]; then
    printf 'cgroup_cpu_max='; cat /sys/fs/cgroup/cpu.max
  fi
  if [[ -r /sys/fs/cgroup/memory.max ]]; then
    printf 'cgroup_memory_max='; cat /sys/fs/cgroup/memory.max
  fi
} > "$OUT/environment.txt"

python3 scripts/verify_results.py --raw "$OUT" --file "$FILE"
