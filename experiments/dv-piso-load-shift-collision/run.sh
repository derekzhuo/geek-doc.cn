#!/usr/bin/env bash
set -u
cd "$(dirname "$0")"
mkdir -p build logs
rm -f logs/run1.log logs/good-check.log logs/fault-check.log logs/simulation.log logs/vectors.txt

{
  echo "make run"
  python3 gen_vectors.py || exit 1
  iverilog -g2012 -Wall -s tb_piso_load_shift -o build/sim.vvp \
    rtl/piso_load_shift.sv tb/tb_piso_load_shift.sv || exit 1
  vvp build/sim.vvp +STIM=logs/vectors.txt | tee logs/simulation.log
  test "${PIPESTATUS[0]}" -eq 0 || exit 1

  python3 reference_check.py --vectors logs/vectors.txt \
    --trace logs/simulation.log --side good | tee logs/good-check.log
  good_exit=${PIPESTATUS[0]}
  test "$good_exit" -eq 0 || exit 1

  set +e
  python3 reference_check.py --vectors logs/vectors.txt \
    --trace logs/simulation.log --side fault | tee logs/fault-check.log
  fault_exit=${PIPESTATUS[0]}
  set -e
  python3 audit.py "$fault_exit" || exit 1
  .venv/bin/python test_cocotb.py || exit 1
} 2>&1 | tee logs/run1.log
exit "${PIPESTATUS[0]}"
