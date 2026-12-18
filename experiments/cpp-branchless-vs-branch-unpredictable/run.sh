#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

ROUNDS="${ROUNDS:-7}"
N="${N:-67108864}"
CXX="${CXX:-g++}"

make clean >/dev/null
mkdir -p results

{
  echo "# branch vs branchless controlled scalar benchmark"
  echo "command=ROUNDS=$ROUNDS N=$N bash run.sh"
  echo "date_utc=$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  echo "kernel=$(uname -r -m)"
  . /etc/os-release
  echo "os=$PRETTY_NAME"
  echo "virt=$(systemd-detect-virt 2>/dev/null || echo unknown)"
  lscpu | grep -E '^(Model name|CPU\(s\)|Vendor ID|Hypervisor vendor):' || true
  echo "compiler=$($CXX --version | head -1)"
  echo "perf=$(perf --version 2>&1)"
  echo "perf_event_paranoid=$(cat /proc/sys/kernel/perf_event_paranoid)"
  echo "rounds=$ROUNDS count_per_round=$N"
  echo "build_flags=-O2 -std=c++17 -Wall -Wextra -fno-if-conversion -fno-if-conversion2 -fno-tree-vectorize -fno-tree-slp-vectorize"
  echo "pinning=taskset -c 0 when available"
  echo

  make bin/bench CXX="$CXX"
  objdump -d -C --no-show-raw-insn bin/bench > results/disassembly.txt
  echo "disassembly=results/disassembly.txt"
  echo

  ROUNDS="$ROUNDS" N="$N" python3 run_bench.py
} 2>&1 | tee results/run.log
