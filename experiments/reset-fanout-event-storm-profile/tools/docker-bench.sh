#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
EXPERIMENT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
cd "$EXPERIMENT_DIR"

IMAGE="${IMAGE:-geek-eda:ccache}"
ROUNDS="${ROUNDS:-5}"
MOUNT="$REPO_ROOT:/work"
WD="/work/experiments/reset-fanout-event-storm-profile"

docker run --rm -v "$MOUNT" -w "$WD" -e ROUNDS="$ROUNDS" "$IMAGE" bash -c "make all && bash tools/bench.sh $ROUNDS"
node tools/summarize.mjs
