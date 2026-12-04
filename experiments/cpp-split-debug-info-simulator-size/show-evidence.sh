#!/usr/bin/env bash
# 终端证据展示：把体积、等价签名与三种形态的崩溃栈关键行压缩到一屏。
set -euo pipefail
cd "$(dirname "$0")"

echo "==== toolchain ===="
g++ --version | head -1; gdb --version | head -1

echo; echo "==== artifact byte sizes (text/data/bss identical) ===="
ls -l build/full/sim build/split/sim build/split/sim.debug build/stripped/sim build/nog/sim \
  | awk '{printf "%10d  %s\n", $5, $9}'
size build/full/sim build/stripped/sim | awk 'NR==1 || /sim/'

echo; echo "==== functional equivalence (signatures must match) ===="
grep signature results/runtime.log

echo; echo "==== gdb backtrace: full (debug embedded) ===="
grep -E "SIGSEGV|^#" results/gdb-full.log | head -4

echo; echo "==== gdb backtrace: split (via .gnu_debuglink) ===="
grep -E "SIGSEGV|^#" results/gdb-split.log | head -4

echo; echo "==== gdb backtrace: stripped (no symbols) ===="
grep -E "SIGSEGV|^#" results/gdb-stripped.log | head -4
