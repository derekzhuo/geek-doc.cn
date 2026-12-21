#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

if command -v ngspice >/dev/null 2>&1; then
  if ! ngspice --version | grep -q 'ngspice-42'; then
    echo "ngspice-42 is required; refusing to mix simulator versions" >&2
    exit 1
  fi
  python3 run_experiments.py
else
  if ! command -v docker >/dev/null 2>&1; then
    echo "Neither ngspice nor Docker is available" >&2
    exit 1
  fi
  docker run --rm \
    --name current-mirror-vds-systematic-error \
    -e TZ="${TZ:-Asia/Shanghai}" \
    -v "$PWD:/work" \
    -w /work \
    geek-eda:analog \
    bash -lc "python3 run_experiments.py"
fi
