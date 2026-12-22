#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="$HERE/results"
IMAGE="${IMAGE:-geek-eda:xv6}"

command -v docker >/dev/null
mkdir -p "$OUT"

docker run --rm --platform linux/amd64 \
  -v "$HERE:/work/xo021:ro" \
  -v "$OUT:/out" \
  "$IMAGE" bash /work/xo021/experiment.sh
