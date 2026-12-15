#!/usr/bin/env bash
set -euo pipefail

IMAGE="${IMAGE:-geek-eda:xv6}"
CONTAINER="${CONTAINER:-xo002-source-map-$$}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RESULTS="$HERE/results"

mkdir -p "$RESULTS"
docker run -d --name "$CONTAINER" -w /work "$IMAGE" sleep infinity >/dev/null

cleanup() {
  if [[ "${KEEP_CONTAINER:-0}" != "1" ]]; then
    docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

docker cp "$HERE/experiment.sh" "$CONTAINER:/work/experiment.sh"
docker exec "$CONTAINER" bash /work/experiment.sh 2>&1 | tee "$RESULTS/build-session.log"
