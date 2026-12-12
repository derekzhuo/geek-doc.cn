#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
EXPERIMENT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
cd "$EXPERIMENT_DIR"

IMAGE="${IMAGE:-geek-eda:ccache}"
MOUNT="$REPO_ROOT:/work"
WD="/work/experiments/reset-fanout-event-storm-profile"

docker run --rm -v "$MOUNT" -w "$WD" "$IMAGE" bash -c 'make all && obj_dir/Vtop long 1024 10000 results/func_long && obj_dir/Vtop short 64 10000 results/func_short && obj_dir/Vtop init 1 10000 results/func_init'
node tools/validate.mjs
