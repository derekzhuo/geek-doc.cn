#!/usr/bin/env bash
# 静态证据：lint 告警、--stats 调度差异、生成代码里的收敛迭代循环、告警豁免对照。
set -uo pipefail
cd "$(dirname "$0")/.."
mkdir -p results/static
N="${N:-16}"

echo "== [1] verilator --lint-only -Wall（loop 预期 UNOPTFLAT 且非零退出） =="
for m in ring_loop ring_flat ring_cut; do
  log="results/static/lint_${m}.log"
  verilator --lint-only -Wall -GN="$N" "rtl/${m}.sv" >"$log" 2>&1
  echo "lint $m exit=$? -> $log"
done

echo "== [2] --stats：组合类规模与 DepSet 差异 =="
: > results/static/stats-summary.log
for m in ring_loop ring_flat ring_cut; do
  dir="results/static/stats_${m}"
  rm -rf "$dir"
  verilator --cc -Wno-fatal --stats -GN="$N" --top-module "$m" \
    "rtl/${m}.sv" -Mdir "$dir" >/dev/null 2>&1
  stat_file=$(find "$dir" -name '*__stats.txt' | head -1)
  dep_count=$(ls "$dir"/*DepSet*.cpp 2>/dev/null | wc -l)
  {
    echo "### $m ($stat_file)"
    grep -E 'Scheduling, size of class|Optimizations, Combined CFuncs' "$stat_file"
    echo "DepSet .cpp count: $dep_count"
  } >> results/static/stats-summary.log
  # 只保留 stats 摘要，生成 C++ 属可重建产物不入库
  find "$dir" -type f ! -name '*__stats.txt' -delete
done
cat results/static/stats-summary.log

echo "== [3] 生成代码里的收敛迭代硬上限（来自 make all 的构建产物） =="
{
  echo "### loop 模型 __VicoContinue 迭代循环出现位置："
  grep -rn 'while (__VicoContinue)' obj_dir/loop --include='*.cpp' || true
  echo
  echo "### 迭代计数与 100 趟硬上限、致命错误文案："
  grep -rn -B1 -A2 '0x64U < __VicoIterCount' obj_dir/loop --include='*.cpp' || true
  grep -rn 'Input combinational region did not converge' obj_dir/loop --include='*.cpp' || true
  echo
  echo "### 对照：通用 ico 迭代外壳与 fatal 字符串两个模型都会生成，不能作为有环判据"
  echo "loop fatal sites: $(grep -rl 'did not converge' obj_dir/loop --include='*.cpp' | wc -l)"
  echo "flat fatal sites: $(grep -rl 'did not converge' obj_dir/flat --include='*.cpp' | wc -l)"
  echo "loop ico 迭代 while: $(grep -rc 'while (__VicoContinue)' obj_dir/loop --include='*.cpp' | awk -F: '{s+=$2} END {print s}')"
  echo "flat ico 迭代 while: $(grep -rc 'while (__VicoContinue)' obj_dir/flat --include='*.cpp' | awk -F: '{s+=$2} END {print s}')"
  echo "真正判据 = --stats 的 hybrid 类（loop 225 / flat 0）+ gprof 运行时趟数（loop >0 / flat 恒 0）"
} | tee results/static/generated-iteration.log

echo "== [4] 告警豁免对照：-Wno-UNOPTFLAT 只压告警，stats 签名不变 =="
verilator --lint-only -GN="$N" -Wno-UNOPTFLAT rtl/ring_loop.sv \
  >results/static/lint_loop_waived.log 2>&1
echo "waived lint exit=$?（0 = 告警被压住）"
dir="results/static/stats_ring_loop_waived"
rm -rf "$dir"
verilator --cc -Wno-UNOPTFLAT --stats -GN="$N" --top-module ring_loop \
  rtl/ring_loop.sv -Mdir "$dir" >/dev/null 2>&1
grep -E 'Scheduling, size of class|Optimizations, Combined CFuncs' \
  "$dir"/Vring_loop__stats.txt | tee results/static/waived-stats.log
find "$dir" -type f ! -name '*__stats.txt' -delete
