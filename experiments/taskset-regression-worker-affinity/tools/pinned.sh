#!/usr/bin/env bash
# B 组：独立绑核，8 个 worker 各自钉在 CPU 0..7，互不重叠。
set -euo pipefail
source "$(dirname "$0")/common.sh"

launch() {
    taskset -c "$1" "$WORKER" "$1" "$ITER"
}

collect pinned launch
