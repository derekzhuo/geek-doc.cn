#!/usr/bin/env bash
# 功能向量：loop/flat/cut 同激励指纹、阴性对照、确定性复跑。
set -euo pipefail
cd "$(dirname "$0")/.."
CYCLES="${CYCLES:-200000}"
exec > >(tee results/functional.log) 2>&1

obj_dir/loop/Vring_loop "$CYCLES" results/func_loop
obj_dir/flat/Vring_flat "$CYCLES" results/func_flat
obj_dir/cut/Vring_cut   "$CYCLES" results/func_cut
# 阴性对照：固定窗口翻转一位 pri，指纹必须改变
obj_dir/loop/Vring_loop "$CYCLES" results/func_loop_perturb perturb
# 确定性复跑：同参数独立进程，结果必须逐字节一致
obj_dir/loop/Vring_loop "$CYCLES" results/rerun_loop

if command -v node >/dev/null 2>&1; then
  node tools/validate.mjs
else
  echo "node unavailable; run tools/docker-functional.sh on the host"
fi
