#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
ROUNDS="${ROUNDS:-7}"
N="${N:-1000000}"
KEY_RANGE="${KEY_RANGE:-10000000}"
QUERIES="${QUERIES:-200000}"

printf 'COMMAND bash scripts/run-all.sh\n'
printf 'RUN_START_UTC '; date -u '+%Y-%m-%dT%H:%M:%SZ'
printf 'SYSTEM '; uname -srm
if [[ -r /etc/os-release ]]; then
  # shellcheck disable=SC1091
  source /etc/os-release
  printf 'OS %s\n' "${PRETTY_NAME:-unknown}"
fi
if command -v lscpu >/dev/null 2>&1; then
  lscpu | grep -E '^(Architecture|CPU\(s\)|Model name|Thread per core|Core per socket|Socket|CPU max MHz|Virtualization):' || true
else
  grep -m1 'model name' /proc/cpuinfo || true
fi
if [[ -r /sys/fs/cgroup/cpu.max ]]; then
  printf 'CGROUP cpu.max=%s\n' "$(< /sys/fs/cgroup/cpu.max)"
else
  printf 'CGROUP cpu.max=unavailable\n'
fi
if [[ -r /sys/fs/cgroup/cpuset.cpus.effective ]]; then
  printf 'CGROUP cpuset.cpus.effective=%s\n' "$(< /sys/fs/cgroup/cpuset.cpus.effective)"
else
  printf 'CGROUP cpuset.cpus.effective=unavailable\n'
fi
if [[ -r /sys/fs/cgroup/memory.max ]]; then
  printf 'CGROUP memory.max=%s\n' "$(< /sys/fs/cgroup/memory.max)"
else
  printf 'CGROUP memory.max=unavailable\n'
fi
g++ --version | head -1
make --version | head -1
python3 --version

printf '\n=== BUILD AND SMOKE TEST ===\n'
make clean
make all
make test
make sanitize

printf '\n=== GENERATE FULL DATASETS ===\n'
python3 generate_inputs.py --n "$N" --key-range "$KEY_RANGE" --queries "$QUERIES" \
  --output-dir data
sha256sum data/*.u32 | sort -k2 > results/input-sha256.txt
sha256sum -c results/input-sha256.txt
python3 verify_inputs.py --data-dir data

printf '\n=== MEASURED RUN ===\n'
./build/bench --data-dir data --results-dir results --rounds "$ROUNDS"

printf '\n=== ANALYSIS ===\n'
python3 analyze.py results/raw/rounds.csv --manifest data/manifest.json \
  --results-dir results

printf 'RUN_END_UTC '; date -u '+%Y-%m-%dT%H:%M:%SZ'
