#!/usr/bin/env bash
# CB041: gate driver peak current and gate transition time (ngspice-47)
# Vdrive=10V, Qg=25nC -> linear gate capacitance Cg=Qg/Vdrive=2.5nF; Rtot in {2,5,10} ohm; Ilim in {100A(unlimited),0.5A}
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
  echo "Vdrive=10V | Qg=25nC -> Cg=Qg/Vdrive=2.5nF (linear gate capacitance) | Rtot in {2,5,10} ohm x Ilim in {100A(unlimited),0.5A}"
  echo "Driver: Bdrv 0 g I = min((V(drv)-V(g))/Rtot, Ilim); metrics: Ipeak, t(Vg=3V), t(Vg=9V=90%)"
  echo "===== 6 GROUPS ====="
} > "$OUT"

python3 "$ROOT/scripts/analyze.py" "$TMP" "$OUT"
echo "RUN_DONE" >> "$OUT"
