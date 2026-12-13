#!/usr/bin/env bash
# gprof 剖析：用 ico_comb（组合收敛函数）调用次数量化每个 eval 的收敛趟数。
# 同一模型跑 mixed（保持窗）与 worstcycle（每拍旋转单请求）两种激励。
set -euo pipefail
cd "$(dirname "$0")/.."
CYCLES="${CYCLES:-1000000}"
mkdir -p results/prof

run_prof() {
  local mode="$1" stim="$2" stimarg="$3" bin="$4"
  local dir="results/prof/${mode}_${stim}"
  rm -rf "$dir" gmon.out
  mkdir -p "$dir"
  # loop 二进制第 3 参数位是 perturb，模式在第 4 位，需补空串占位
  if [ "$mode" = "loop" ]; then
    (cd "$dir" && "../../../$bin" "$CYCLES" "prof_tmp" "" $stimarg >run.log 2>&1) || true
  else
    (cd "$dir" && "../../../$bin" "$CYCLES" "prof_tmp" $stimarg >run.log 2>&1) || true
  fi
  rm -f "$dir"/prof_tmp.*
  [ -f gmon.out ] && mv gmon.out "$dir/gmon.out"
  gprof "$bin" "$dir/gmon.out" >"$dir/profile.txt" 2>/dev/null
  # 只取 flat profile 的函数行（行尾是 )），调用图行不计入
  awk '/ico_comb__TOP|eval_phase__ico/ && $NF ~ /\)$/ {print}' \
    "$dir/profile.txt" >"$dir/ico-calls.txt" || true
  local calls evals
  calls=$(awk '{s+=$4} END {print s+0}' "$dir/ico-calls.txt")
  evals="$CYCLES"
  printf '%s\t%s\t%s\t%.3f\n' "$mode" "$stim" "$calls" \
    "$(awk -v c="$calls" -v e="$evals" 'BEGIN {print c/e}')"
}

: > results/prof/pass-count.tsv
echo -e "model\tstimulus\tico_calls\tcalls_per_eval" | tee results/prof/pass-count.tsv
for stim in mixed worstcycle; do
  arg=""; [ "$stim" = "worstcycle" ] && arg="worstcycle"
  run_prof loop "$stim" "$arg" obj_dir/prof_loop/Vring_loop | tee -a results/prof/pass-count.tsv
  run_prof flat "$stim" "$arg" obj_dir/prof_flat/Vring_flat | tee -a results/prof/pass-count.tsv
done
