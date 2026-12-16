#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
OUT="${1:-results/raw}"
printf '$ bash verify.sh %s\n' "$OUT"
python3 scripts/test_generator.py
python3 scripts/verify_results.py --out "$OUT"
