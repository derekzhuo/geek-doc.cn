#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RESULTS="$HERE/results"
IMAGE="${IMAGE:-geek-eda:xv6}"

command -v docker >/dev/null
mkdir -p "$RESULTS"

docker run --rm --platform linux/amd64 \
  -v "$HERE:/work/xo006:ro" \
  -v "$RESULTS:/out" \
  "$IMAGE" bash /work/xo006/experiment.sh
