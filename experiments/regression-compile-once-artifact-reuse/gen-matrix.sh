#!/usr/bin/env bash
# Render matrix.tsv into a reader-friendly markdown table.
set -euo pipefail
cd "$(dirname "$0")"
[ -f matrix.tsv ] || { echo "run run.sh first" >&2; exit 1; }
{
  echo "| 指标 | 数值 |"
  echo "|---|---|"
  tail -n +2 matrix.tsv | awk -F '\t' '{ printf "| %s | %s |\n", $1, $2 }'
} > matrix.md
cat matrix.md
