#!/usr/bin/env bash
# 宿主侧入口：容器内每模式独立进程跑 5 轮基准，回宿主汇总中位数与区间。
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
EXPERIMENT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
cd "$EXPERIMENT_DIR"

IMAGE="${IMAGE:-geek-eda:ccache}"
ROUNDS="${ROUNDS:-5}"
HALF="${HALF:-2000000}"
MOUNT="$REPO_ROOT:/work"
WD="/work/experiments/clock-generator-event-reduction-simulation"

docker run --rm -v "$MOUNT" -w "$WD" "$IMAGE" \
  bash -c "make all && bash tools/bench.sh $ROUNDS $HALF"
node tools/summarize.mjs
