#!/usr/bin/env bash
# 环深 x 收敛趟数扫描：worstcycle 激励（每拍旋转单请求）下，
# 用 gprof 精确计数不同 N 的 ico_comb 调用次数/eval，直接量化收敛深度。
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
CYCLES="${CYCLES:-200000}"
mkdir -p results/prof
out="results/prof/pass-count-sweep.tsv"
echo -e "N\tstimulus\tico_calls\tcalls_per_eval" > "$out"

for N in 4 8 16 32; do
  dir="obj_dir/prof_sweep_${N}"
  verilator --cc --exe --build -O2 -Wno-fatal --prof-c -Mdir "$dir" \
    --top-module ring_loop -GN="$N" \
    -CFLAGS "-std=c++17 -O2 -I$ROOT/cpp -DN_OVERRIDE=$N" \
    "$ROOT/rtl/ring_loop.sv" "$ROOT/cpp/tb_loop.cpp" >/dev/null 2>&1
  work="results/prof/sweep_${N}"
  rm -rf "$work" gmon.out
  mkdir -p "$work"
  (cd "$work" && "../../../$dir/Vring_loop" "$CYCLES" prof_tmp "" worstcycle >run.log 2>&1) || true
  rm -f "$work"/prof_tmp.*
  [ -f gmon.out ] && mv gmon.out "$work/gmon.out"
  gprof "$dir/Vring_loop" "$work/gmon.out" >"$work/profile.txt" 2>/dev/null
  awk '/ico_comb__TOP|eval_phase__ico/ && $NF ~ /\)$/ {print}' \
    "$work/profile.txt" >"$work/ico-calls.txt" || true
  calls=$(awk '{s+=$4} END {print s+0}' "$work/ico-calls.txt")
  printf '%d\tworstcycle\t%s\t%.3f\n' "$N" "$calls" \
    "$(awk -v c="$calls" -v e="$CYCLES" 'BEGIN {print c/e}')" >> "$out"
done
cat "$out"
