#!/usr/bin/env bash
# CB035: RC reset vs voltage supervisor (ngspice-47)
# VDD=3.3V; RC: Rrc=10k Crc=100n (tau=1ms); SUP: 2.93V/2.8V hysteresis, 5ms delay
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/results/run1.log"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$ROOT/results"

{
  echo "COMMAND: bash scripts/run.sh"
  echo "===== ENVIRONMENT ====="
  date -u '+UTC %Y-%m-%dT%H:%M:%SZ'
  echo "******"
  ngspice -v | head -3
  echo "VDD=3.3V | RC: Rrc=10k Crc=100n tau=1ms | SUP: Vth_rise=2.93V Vth_fall=2.8V delay=5ms Ctd=1n Ichg=0.2uA Idis=200uA"
  echo "RC node = V(rr); supervisor output = V(rs); release threshold reported at Vih=2.00V and 2.31V"
} > "$OUT"

python3 "$ROOT/scripts/analyze.py" "$TMP" "$OUT"
echo "RUN_DONE" >> "$OUT"
