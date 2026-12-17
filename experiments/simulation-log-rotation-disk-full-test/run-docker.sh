#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"
RESULTS="${1:-results/reproduced}"
IMAGE="${IMAGE:-ubuntu:24.04}"
mkdir -p "$RESULTS"
RESULTS_ABS="$(cd "$RESULTS" && pwd)"
case "$RESULTS_ABS" in
  "$ROOT"/*) RESULTS_REL="${RESULTS_ABS#"$ROOT"/}" ;;
  *) echo "results directory must be inside the experiment directory: $RESULTS_ABS" >&2; exit 2 ;;
esac

if [[ "$(find "$RESULTS_ABS" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')" != "0" ]]; then
  echo "results directory must be empty: $RESULTS_ABS" >&2
  exit 2
fi

SETUP=''
if [[ "$IMAGE" == ubuntu:* ]]; then
  SETUP='apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq gcc python3 >/tmp/log-full-apt.log && '
fi

docker run --rm \
  --memory=512m --memory-swap=512m \
  --tmpfs /log:rw,size=8m,nr_inodes=32 \
  -v "$ROOT:/work" -w /work \
  "$IMAGE" \
  bash -lc "${SETUP}make clean && make && python3 run_experiment.py --results '/work/$RESULTS_REL'"

{
    printf '$ python3 verify.py --results %s\n' "$RESULTS_REL"
    python3 verify.py --results "$RESULTS_ABS"
} | tee "$RESULTS_ABS/verify.log"
