#!/bin/bash
# Ring oscillator stage-count comparison (3/5/7). Generate every netlist from
# gen.py, then run ngspice -b with self-describing per-run logs: each log opens
# with the exact command line and closes with the captured return code.
set -euo pipefail
cd "$(dirname "$0")"

NGSPICE="${NGSPICE:-ngspice}"

python3 gen.py
ngspice --version > ngspice-version.log 2>&1 || true

run_one () {
  local tag="$1"
  (
    echo "\$ $NGSPICE -b ${tag}.cir"
    if "$NGSPICE" -b "${tag}.cir"; then rc=0; else rc=$?; fi
    echo "\$ echo rc=${rc}"
    exit "$rc"
  ) > "run-${tag}.log" 2>&1
  echo "done ${tag}"
}

run_one sanity_dc
run_one inv_vtc
run_one inv_step
run_one inv_slew
for n in 3 5 7; do
  run_one "ring${n}"
done
echo "all runs done"
