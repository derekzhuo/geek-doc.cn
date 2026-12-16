#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

SEED="${SEED:-20261217}"
make -j4
python3 scripts/verify.py \
  --sim build/Vtb_top \
  --generator build/gen_stim \
  --results results \
  --seed "$SEED"
