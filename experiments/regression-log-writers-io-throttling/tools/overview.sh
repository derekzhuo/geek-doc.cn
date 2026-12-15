#!/usr/bin/env bash
# 证据总览：只摘录既有 summary.tsv 与 verify.txt，不重新计算、不重跑。
set -euo pipefail
cd "$(dirname "$0")/.."
RESULT_DIR="${1:-results-v2}"

if [[ -t 1 ]]; then
    clear 2>/dev/null || true
fi

echo "== $RESULT_DIR: 8 workers, 64000 lines per worker, all rounds =="
awk -F'\t' 'NR==1 || ($4==8 && ($2=="nolog" || $3==64000))' "$RESULT_DIR/summary.tsv" \
  | awk -F'\t' 'NR==1 {printf "%s %-10s %-6s %8s %9s %9s %8s %7s\n", "round", "mode", "lines", "wall_ms", "cpu_ms", "writes", "disk_ms", "wa"; next}
                {printf "%s %-10s %-6s %8.0f %9.1f %9d %8d %7s\n", $1,$2,$3,$5,$7,$8,$12,$13}'

echo
echo "== 8 workers, 8000 lines: cross-round comparison =="
awk -F'\t' 'NR>1 && $4==8 && $3==8000 {wafmt=($13=="NA" ? "NA" : $13 "%"); printf "r%s %-10s wall=%8.0fms cpu=%7.1fms disk=%6dms wa=%s\n", $1,$2,$5,$7,$12,wafmt}' \
  "$RESULT_DIR/summary.tsv"

echo
echo "== row counts and integrity =="
echo "worker rows: $(($(wc -l < "$RESULT_DIR/runs.tsv") - 1))"
echo "groups: $(($(wc -l < "$RESULT_DIR/summary.tsv") - 1))"
echo "log files OK: $(grep -c '^OK .*seq_continuous' "$RESULT_DIR/verify.txt" || true)"
echo "integrity FAIL lines: $(grep -c '^FAIL' "$RESULT_DIR/verify.txt" || true)"
grep 'checksums identical' "$RESULT_DIR/verify.txt" || true
