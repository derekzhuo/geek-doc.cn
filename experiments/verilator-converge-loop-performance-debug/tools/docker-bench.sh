#!/usr/bin/env bash
# 宿主侧入口：容器内 gprof 剖析 + 5 轮基准 + 环深扫描，回宿主汇总中位数。
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
EXPERIMENT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
cd "$EXPERIMENT_DIR"

IMAGE="${IMAGE:-geek-eda:ccache}"
ROUNDS="${ROUNDS:-5}"
CYCLES="${CYCLES:-1000000}"
MOUNT="$REPO_ROOT:/work"
WD="/work/experiments/verilator-converge-loop-performance-debug"

docker run --rm -v "$MOUNT" -w "$WD" "$IMAGE" \
  bash -c "make all && make prof && bash tools/profile.sh && \
           bash tools/bench.sh $ROUNDS $CYCLES && bash tools/sweep.sh"
node tools/summarize.mjs
