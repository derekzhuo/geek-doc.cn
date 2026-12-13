#!/usr/bin/env bash
# D 档：极端超售（4:1），同样 8 个 worker 全部挤在 CPU 0..1。
set -euo pipefail
source "$(dirname "$0")/common.sh"

launch() {
    taskset -c 0-1 "$WORKER" "$1" "$ITER"
}

collect extreme launch
