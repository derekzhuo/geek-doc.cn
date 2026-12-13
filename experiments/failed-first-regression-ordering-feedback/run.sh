#!/usr/bin/env bash
# 全量实验：5 个 sweep，每个 sweep 两种策略各跑 8 轮，再做不变量核验与汇总。
set -euo pipefail
cd "$(dirname "$0")"

SWEEPS="${SWEEPS:-5}"
ROUNDS="${ROUNDS:-8}"
STAMP="$(date +%Y%m%d-%H%M%S)"
ROOT="results/run-$STAMP"
mkdir -p "$ROOT"

for s in $(seq 1 "$SWEEPS"); do
  SW="$ROOT/sweep-$s"
  mkdir -p "$SW"
  echo "== sweep $s/$SWEEPS: fixed order =="
  python3 runner.py --strategy fixed --rounds "$ROUNDS" --out "$SW" --label fixed
  echo "== sweep $s/$SWEEPS: failed-first order =="
  python3 runner.py --strategy failed-first --rounds "$ROUNDS" --out "$SW" --label failed-first
done

python3 verify.py --root "$ROOT" --rounds "$ROUNDS" --sweeps "$SWEEPS"
ln -sfn "run-$STAMP" results/latest
echo "DONE $ROOT"
