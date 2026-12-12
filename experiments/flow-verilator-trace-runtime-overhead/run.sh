#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

mkdir -p results waves

{
  date -u +'date_utc=%Y-%m-%dT%H:%M:%SZ'
  uname -a
  echo "nproc=$(nproc)"
  verilator --version
  g++ --version | head -1
} > results/env.log

echo '$ make clean all'
make clean all > results/build.log 2>&1

echo '$ python3 tools/bench.py'
{
  echo '$ python3 tools/bench.py'
  python3 tools/bench.py
} > results/bench.log

python3 tools/validate.py | tee results/validate.log
