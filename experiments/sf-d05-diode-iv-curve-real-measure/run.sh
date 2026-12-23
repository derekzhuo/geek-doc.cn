#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"

NGSPICE_BIN="${NGSPICE:-ngspice}"
printf 'command: bash run.sh\n'
"$NGSPICE_BIN" --version | sed -n '1,4p'

for temp in 25 75; do
  netlist="diode_iv_${temp}.cir"
  if [[ "$temp" == "25" ]]; then
    netlist="diode_iv.cir"
  fi
  "$NGSPICE_BIN" -b "$netlist" > "results/ngspice-${temp}.log" 2>&1
  if grep -q '^Error:' "results/ngspice-${temp}.log"; then
    cat "results/ngspice-${temp}.log" >&2
    exit 1
  fi
  test -s "results/iv-${temp}.csv"
  printf 'completed temperature: %s C\n' "$temp"
done

python3 summarize.py results/iv-25.csv results/iv-75.csv | tee results/summary.txt
