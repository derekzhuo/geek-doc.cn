#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

ROUNDS="${ROUNDS:-7}"
N="${N:-8388608}"
CXX="${CXX:-g++}"

make clean >/dev/null
mkdir -p results

{
  echo "# likely/unlikely code-layout benchmark"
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
  echo "build_flags=-O2 -std=c++20 -Wall -Wextra -fno-if-conversion -fno-if-conversion2 -fno-tree-vectorize -fno-tree-slp-vectorize"
  echo "pinning=taskset -c 0 when available"
  echo

  make all CXX="$CXX"
  size bin/bench-* | tee results/binary-sizes.txt
  for mode in none true-likely true-unlikely false-unlikely; do
    objdump -d -C --no-show-raw-insn "bin/bench-$mode" > "results/disassembly-$mode.txt"
    readelf -SW "bin/bench-$mode" > "results/sections-$mode.txt"
  done
  echo "disassembly=results/disassembly-<mode>.txt"
  echo

  ROUNDS="$ROUNDS" N="$N" python3 run_bench.py
} 2>&1 | tee results/run.log
