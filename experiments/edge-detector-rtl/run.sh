#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p results

{
  echo "\$ bash run.sh"
  echo "DATE $(date +%Y-%m-%d)"
  echo "PLATFORM $(uname -s) $(uname -m)"
  echo "IVERILOG $(iverilog -V 2>/dev/null | grep 'Icarus Verilog version' | head -1)"
  echo "VERILATOR $(verilator --version)"
  echo "YOSYS $(yosys -V | head -1)"
  echo "---- verilator lint-only ----"
  verilator --lint-only -Wall -Wno-fatal --top-module edge_detector rtl/edge_detector.v
  echo "VERILATOR_LINT=PASS"
  echo "---- yosys stat ----"
  yosys -p 'read_verilog rtl/edge_detector.v; hierarchy -check -top edge_detector; proc; opt; stat' 2>&1 | grep -E '^[[:space:]]*(Number of cells|\$[a-z])'
  echo "---- iverilog + vvp ----"
  iverilog -g2005 -Wall -o results/sim.vvp rtl/edge_detector.v rtl/edge_detector_direct.v tb/tb_edge_detector.v
  vvp results/sim.vvp
} 2>&1 | tee results/run1.log

grep -E '^RESULT=PASS' results/run1.log > /dev/null
