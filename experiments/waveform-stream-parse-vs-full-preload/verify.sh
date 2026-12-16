#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
printf '$ bash verify.sh\n'

make
WORK="$(mktemp -d "${TMPDIR:-/tmp}/wavequery-verify.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
FILE="$WORK/main.wstream"
./wavequery generate "$FILE" --ticks 250000 --signals 32
python3 scripts/functional_checks.py --binary "$ROOT/wavequery" --work "$WORK/functional"
python3 scripts/run_matrix.py \
  --binary "$ROOT/wavequery" --file "$FILE" --rounds "${ROUNDS:-5}" \
  --out "$WORK/raw"
python3 scripts/verify_results.py \
  --raw "$WORK/raw" --file "$FILE" --snapshot results/raw
