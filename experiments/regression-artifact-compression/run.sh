#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
OUT="${1:-results/reproduced}"
ROUNDS="${2:-5}"
RECOMPRESS_ROUNDS="${3:-3}"

if [[ -s "$OUT/runs.csv" ]]; then
  printf 'refusing to overwrite existing measurements: %s/runs.csv\n' "$OUT" >&2
  exit 2
fi
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/regression-compression.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

{
  printf '$ bash run.sh %s %s %s\n' "${1:-results/reproduced}" "$ROUNDS" "$RECOMPRESS_ROUNDS"
  python3 scripts/generate_samples.py \
    --work "$WORK" --manifest "$WORK/raw-manifest.json"
  cp "$WORK/raw-manifest.json" "$OUT/raw-manifest.json"
  python3 scripts/run_matrix.py \
    --work "$WORK" --manifest "$WORK/raw-manifest.json" --out "$OUT" \
    --rounds "$ROUNDS" --recompress-rounds "$RECOMPRESS_ROUNDS"
  python3 scripts/verify_results.py \
    --out "$OUT" --rounds "$ROUNDS" --recompress-rounds "$RECOMPRESS_ROUNDS"
} 2>&1 | tee "$OUT/terminal.log"
