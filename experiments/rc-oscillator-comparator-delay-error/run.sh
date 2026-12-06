#!/bin/bash
# Generate 11 RC relaxation oscillator netlists and run ngspice on each.
set -euo pipefail
cd "$(dirname "$0")"

python3 gen.py
for tag in d0 d50 d100 d200 d500 b30 basym v25 v50 tm40 t85; do
  echo "== ngspice -b $tag.cir"
  ngspice -b "$tag.cir" > "run-$tag.log" 2>&1
done
echo "all runs done"
