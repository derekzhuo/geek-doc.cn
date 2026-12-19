#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT_DIR"

LOG=${1:-results/sim.log}
mkdir -p build "$(dirname "$LOG")"

{
  printf '# command: iverilog -g2012 -s tb_output_reg -o build/tb_output_reg.vvp rtl/fifo_output_reg_variants.v tb/tb_output_reg.v && vvp build/tb_output_reg.vvp\n'
  printf '# date: 2026-12-19\n'
  printf '# tool: Icarus Verilog 13.0 (stable)\n'
  iverilog -g2012 -s tb_output_reg -o build/tb_output_reg.vvp \
    rtl/fifo_output_reg_variants.v tb/tb_output_reg.v
  vvp build/tb_output_reg.vvp
} | tee "$LOG"
