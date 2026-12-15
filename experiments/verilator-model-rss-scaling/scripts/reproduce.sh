#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

OUT="${1:-results/reproduced-$(date -u +%Y%m%dT%H%M%SZ)}"
if [[ -e "$OUT" ]] && [[ -n "$(find "$OUT" -mindepth 1 -print -quit 2>/dev/null)" ]]; then
  printf 'refusing to overwrite nonempty output directory: %s\n' "$OUT" >&2
  exit 2
fi

python3 scripts/run_experiment.py \
  --sizes 1,16,64,256,1024 \
  --rounds 3 \
  --cycles 100000 \
  --out "$OUT"

python3 scripts/verify.py --results "$OUT"
