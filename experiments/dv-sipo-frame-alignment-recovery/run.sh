#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
printf '$ bash run.sh\n'
trap 'rm -rf build' EXIT
mkdir -p build logs
python3 gen_vectors.py logs/vectors.txt
python3 reference.py logs/vectors.txt logs/expected.log
iverilog -g2012 -Wall -s tb_sipo_frame_rx -o build/sim.vvp \
  rtl/sipo_frame_rx.sv tb/tb_sipo_frame_rx.sv
vvp build/sim.vvp +STIM=logs/vectors.txt | tee logs/simulation.log
python3 checker.py logs/expected.log logs/simulation.log --side good | tee logs/good-check.log
set +e
python3 checker.py logs/expected.log logs/simulation.log --side fault | tee logs/fault-check.log
fault_rc=${PIPESTATUS[0]}
set -e
if [ "$fault_rc" -ne 1 ]; then
  printf 'ERROR fault checker exit=%s expected=1\n' "$fault_rc"
  exit 1
fi
printf 'FAULT_CHECK_EXIT %s expected=1\n' "$fault_rc"
python3 audit.py logs/good-check.log logs/fault-check.log
