#!/usr/bin/env bash
# 功能对照演示：单 sweep、4 轮，打印两种策略的执行序列与汇总，供终端展示。
set -euo pipefail
cd "$(dirname "$0")"

OUT="results/functional-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"
ln -sfn "$(basename "$OUT")" results/functional-latest

python3 runner.py --strategy fixed --rounds 4 --out "$OUT" --label fixed
python3 runner.py --strategy failed-first --rounds 4 --out "$OUT" --label failed-first

echo
echo "== first-failure comparison (functional) =="
python3 - "$OUT" <<'PY'
import json, sys
out = sys.argv[1]
for strategy in ("fixed", "failed-first"):
    with open(f"{out}/{strategy}.jsonl", encoding="utf-8") as fh:
        for line in fh:
            rec = json.loads(line)
            ff = rec["first_fail"] or {"id": "-", "index": "-", "wall_ms": "-"}
            print(f"{strategy:13s} r{rec['round']} first_fail={ff['id']} "
                  f"position={ff['index']} wall_ms={ff['wall_ms']} "
                  f"makespan_ms={rec['makespan_ms']} fails={len(rec['fail_set'])}")
PY
echo "FUNCTIONAL DONE $OUT"
