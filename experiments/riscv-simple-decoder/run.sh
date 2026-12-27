#!/usr/bin/env bash
# 一键复跑：生成独立参考向量 → Verilator lint → Yosys 统计 → iverilog 仿真对拍
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p results vectors
LOG=results/run1.log

{
  echo '$ bash run.sh'
  echo "DATE $(date +%F)"
  echo "PLATFORM $(uname -s) $(uname -m)"
  iverilog -V 2>&1 | sed -n '1p' | sed 's/^/IVERILOG /'
  verilator --version | sed 's/^/VERILATOR /'
  yosys -V | sed 's/^/YOSYS /'
  python3 --version | sed 's/^/PYTHON /'

  echo "---- generate vectors (python3 scripts/gen_vectors.py) ----"
  python3 scripts/gen_vectors.py vectors/rv64i_subset_vectors.txt

  echo "---- verilator lint-only ----"
  verilator --lint-only -Wall -Wno-fatal --top-module riscv_simple_decoder rtl/riscv_simple_decoder.v
  echo "VERILATOR_LINT=PASS"

  echo "---- yosys stat ----"
  yosys -p 'read_verilog rtl/riscv_simple_decoder.v; hierarchy -top riscv_simple_decoder; proc; opt; memory; opt; stat' 2>&1 \
    | sed -n '/^=== riscv_simple_decoder ===/,/^End of script/p' | sed '$d'

  echo "---- iverilog + vvp ----"
  iverilog -g2005 -Wall -o results/tb_riscv_simple_decoder.vvp rtl/riscv_simple_decoder.v tb/tb_riscv_simple_decoder.v
  vvp results/tb_riscv_simple_decoder.vvp +VEC=vectors/rv64i_subset_vectors.txt
} 2>&1 | tee "$LOG"

grep -q '^RESULT=PASS' "$LOG"
