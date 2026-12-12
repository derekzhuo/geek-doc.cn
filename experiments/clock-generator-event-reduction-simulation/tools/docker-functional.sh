#!/usr/bin/env bash
# 宿主侧入口：在 geek-eda:ccache 容器内跑功能/阴性对照/复位后独立重跑，
# 回到宿主用 node 做等价对账（容器镜像不含 node）。
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
EXPERIMENT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
cd "$EXPERIMENT_DIR"

IMAGE="${IMAGE:-geek-eda:ccache}"
HALF="${HALF:-2000000}"
MOUNT="$REPO_ROOT:/work"
WD="/work/experiments/clock-generator-event-reduction-simulation"

docker run --rm -v "$MOUNT" -w "$WD" "$IMAGE" bash -c "
  make all &&
  obj_dir/dupe/Vtop_dupe      $HALF results/func_dupe normal &&
  obj_dir/shared/Vtop_shared  $HALF results/func_shared &&
  obj_dir/dupe/Vtop_dupe      $HALF results/func_dupe_phase phase &&
  obj_dir/dupe_enmm/Vtop_dupe $HALF results/func_dupe_enmm normal &&
  obj_dir/dupe/Vtop_dupe      $HALF results/reset_dupe normal
"
node tools/validate.mjs
