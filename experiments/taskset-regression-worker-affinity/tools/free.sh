#!/usr/bin/env bash
# A 组：自由调度，不设 CPU 亲和性，内核 CFS 在 12 个核上自行放置与迁移。
set -euo pipefail
source "$(dirname "$0")/common.sh"

launch() {
    "$WORKER" "$1" "$ITER"
}

collect free launch
