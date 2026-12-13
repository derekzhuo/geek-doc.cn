#!/usr/bin/env bash
# C 组：重叠绑核（2:1 超售），8 个 worker 全部只允许跑在 CPU 0..3。
set -euo pipefail
source "$(dirname "$0")/common.sh"

launch() {
    taskset -c 0-3 "$WORKER" "$1" "$ITER"
}

collect overlap launch
