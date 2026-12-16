#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

TXNS="${TXNS:-8388608}"
ROUNDS="${ROUNDS:-5}"
PREGEN_ROUNDS="${PREGEN_ROUNDS:-3}"
SEED="${SEED:-20261217}"

make -j4
mkdir -p results/raw
{
  printf 'date_utc=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf 'system=%s\n' "$(uname -srm)"
  verilator --version
  g++ --version | head -n 1
  python3 --version
  printf 'txns=%s\nrounds=%s\npregen_rounds=%s\nseed=%s\n' \
    "$TXNS" "$ROUNDS" "$PREGEN_ROUNDS" "$SEED"
  printf 'measurement=fork+exec and wait4 rusage per child; wall includes process startup; compile excluded\n'
  printf 'cache=%s file generations followed by one unmeasured full replay per mode; warm page cache, no drop_caches\n' "$PREGEN_ROUNDS"
  printf 'hash=FNV-1a 64 over all 16 input record bytes and over expected id plus actual output data\n'
} > results/environment.txt
printf '%s\n' "$SEED" > results/seed.txt

python3 scripts/benchmark.py \
  --sim build/Vtb_top \
  --generator build/gen_stim \
  --results results \
  --txns "$TXNS" \
  --seed "$SEED" \
  --rounds "$ROUNDS" \
  --pregen-rounds "$PREGEN_ROUNDS"

python3 scripts/verify.py \
  --sim build/Vtb_top \
  --generator build/gen_stim \
  --results results \
  --seed "$SEED" \
  --pregen-rounds "$PREGEN_ROUNDS"
