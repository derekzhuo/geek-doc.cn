#!/usr/bin/env bash
# 全量实验：稳定 hash 分片与动态领取各跑 3 轮，再做单进程失败复现与不变量核验。
set -euo pipefail

cd "$(dirname "$0")"
WORKERS=4
TESTS=48
FAIL_IDS=7,23
STAMP=$(date +%Y%m%d-%H%M%S)
ROOT="results/run-$STAMP"
mkdir -p "$ROOT"

echo "== stable-hash sharding, 3 repeats =="
for i in 1 2 3; do
  python3 runners/shard_runner.py --workers "$WORKERS" --tests "$TESTS" \
    --out "$ROOT" --label "hash-run-$i" || true
done

echo "== dynamic claim, 3 repeats =="
for i in 1 2 3; do
  python3 runners/claim_runner.py --workers "$WORKERS" --tests "$TESTS" \
    --out "$ROOT" --label "claim-run-$i" || true
done

echo "== standalone reproduction of failing tests =="
mkdir -p "$ROOT/standalone"
for id in 7 23; do
  python3 fake_sim.py --test-id "$id" --out "$ROOT/standalone" \
    | tee "$ROOT/standalone/test-$id.log" || true
done

echo "== invariant verification =="
python3 verify.py --root "$ROOT" --workers "$WORKERS" --tests "$TESTS" \
  --fail-ids "$FAIL_IDS" --standalone-dir "$ROOT/standalone" \
  | tee "$ROOT/verify.log"

python3 snapshot.py --root "$ROOT"
ln -sfn "run-$STAMP" results/latest
echo "DONE $ROOT"
