#!/usr/bin/env bash
# 宿主侧入口：容器内每模式独立进程跑 5 轮基准，回宿主汇总中位数与区间。
set -euo pipefail
cd "$(dirname "$0")/.."

IMAGE="${IMAGE:-geek-eda:ccache}"
ROUNDS="${ROUNDS:-5}"
HALF="${HALF:-2000000}"
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MOUNT="$REPO_ROOT:/work"
WD="/work/experiments/clock-generator-event-reduction-simulation"

docker run --rm -v "$MOUNT" -w "$WD" "$IMAGE" \
  bash -c "make all && bash tools/bench.sh $ROUNDS $HALF"
node tools/summarize.mjs
