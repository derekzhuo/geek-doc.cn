#!/usr/bin/env bash
# 宿主侧入口：容器内跑静态证据 + 功能对账 + 不收敛实证，回宿主 node 对账。
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
EXPERIMENT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
cd "$EXPERIMENT_DIR"

IMAGE="${IMAGE:-geek-eda:ccache}"
MOUNT="$REPO_ROOT:/work"
WD="/work/experiments/verilator-converge-loop-performance-debug"

docker run --rm -v "$MOUNT" -w "$WD" "$IMAGE" bash -c "
  make all &&
  bash tools/lint-static.sh &&
  bash tools/functional.sh &&
  bash tools/osc-fatal.sh
"
node tools/validate.mjs
