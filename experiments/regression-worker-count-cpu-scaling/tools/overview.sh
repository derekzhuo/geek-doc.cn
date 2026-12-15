#!/usr/bin/env bash
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
OUTDIR=${1:-results}
python3 tools/summarize.py "$OUTDIR"
