#!/usr/bin/env bash
# 同一 Verilator 生成模型，按 C++ 优化等级 -O0/-O2/-O3 冷构建并对比长仿真吞吐。
# 用法：bash run.sh [周期数，默认 2000000]
set -euo pipefail
CYCLES="${1:-2000000}"
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
rm -rf build && mkdir -p build logs
for OPT in O0 O2 O3; do
  MDIR="build/obj_$OPT"
  { /usr/bin/time -p verilator --cc rtl/mac_chain.sv --exe tb.cpp --Mdir "$MDIR"; } 2>logs/gen_$OPT.log
  { /usr/bin/time -p make -C "$MDIR" -f Vmac_chain.mk OPT_FAST="-$OPT" OPT_GLOBAL="-$OPT"; } >logs/build_$OPT.log 2>&1
  GEN=$(awk '/real/{print $2}' logs/gen_$OPT.log)
  BLD=$(awk '/real/{print $2}' logs/build_$OPT.log | tail -1)
  echo "=== -$OPT  gen=${GEN}s build=${BLD}s ==="
  for r in 1 2 3; do "$MDIR/Vmac_chain" "$CYCLES"; done
done
