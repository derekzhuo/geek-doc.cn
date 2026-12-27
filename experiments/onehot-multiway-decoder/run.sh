#!/usr/bin/env bash
# 一键复跑：生成独立参考向量 → Verilator lint → Yosys 单元统计 → iverilog 仿真对拍
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p results vectors
LOG=results/run1.log

# 取 Yosys 输出中最后一个 「Number of cells」 统计块（扁平化后的整模块合计）
last_stat() {
  awk '
    /Number of cells:/ {
      buf = $0; getline
      while ($0 ~ /^[[:space:]]+\$/) { buf = buf "\n" $0; getline }
      last = buf
    }
    END { print last }
  '
}

ys_generic() { # label, chparam(可空), top, files
  local label="$1" chp="$2" top="$3" files="$4"
  local script="read_verilog $files;"
  if [ -n "$chp" ]; then script="$script chparam $chp;"; fi
  script="$script hierarchy -top $top; proc; opt; stat"
  echo "---- yosys generic cells: $label ----"
  yosys -p "$script" 2>&1 | last_stat
}

ys_synth() { # label, chparam(可空), top, files
  local label="$1" chp="$2" top="$3" files="$4"
  local script="read_verilog $files;"
  if [ -n "$chp" ]; then script="$script chparam $chp;"; fi
  script="$script synth -top $top; stat"
  echo "---- yosys synth gates: $label ----"
  yosys -p "$script" 2>&1 | last_stat
}

{
  echo '$ bash run.sh'
  echo "DATE $(date +%F)"
  echo "PLATFORM $(uname -s) $(uname -m)"
  iverilog -V 2>&1 | sed -n '1p' | sed 's/^/IVERILOG /'
  verilator --version | sed 's/^/VERILATOR /'
  yosys -V | sed 's/^/YOSYS /'
  python3 --version | sed 's/^/PYTHON /'

  echo "---- generate vectors (python3 scripts/gen_vectors.py) ----"
  python3 scripts/gen_vectors.py vectors/onehot_decoder_vectors.txt

  echo "---- verilator lint-only ----"
  verilator --lint-only -Wall -Wno-fatal --top-module onehot_decoder rtl/onehot0_check.v rtl/onehot_decoder.v
  verilator --lint-only -Wall -Wno-fatal --top-module priority_encoder rtl/priority_encoder.v
  verilator --lint-only -Wall -Wno-fatal --top-module priority_chain_nonmutex rtl/priority_chain_nonmutex.v
  echo "VERILATOR_LINT=PASS"

  echo "---- yosys: area / gate count comparison ----"
  ys_generic "onehot_decoder N=3 (with onehot0 check)" "" onehot_decoder "rtl/onehot0_check.v rtl/onehot_decoder.v"
  ys_synth   "onehot_decoder N=3 (with onehot0 check)" "" onehot_decoder "rtl/onehot0_check.v rtl/onehot_decoder.v"
  ys_generic "onehot_decoder N=3 (decode core only, CHECK_EN=0)" "-set CHECK_EN 0 onehot_decoder" onehot_decoder "rtl/onehot0_check.v rtl/onehot_decoder.v"
  ys_synth   "onehot_decoder N=3 (decode core only, CHECK_EN=0)" "-set CHECK_EN 0 onehot_decoder" onehot_decoder "rtl/onehot0_check.v rtl/onehot_decoder.v"
  ys_generic "onehot_decoder N=4 (with onehot0 check)" "-set N 4 onehot_decoder" onehot_decoder "rtl/onehot0_check.v rtl/onehot_decoder.v"
  ys_synth   "onehot_decoder N=4 (with onehot0 check)" "-set N 4 onehot_decoder" onehot_decoder "rtl/onehot0_check.v rtl/onehot_decoder.v"
  ys_generic "onehot0_check W=8 (standalone)" "" onehot0_check "rtl/onehot0_check.v"
  ys_synth   "onehot0_check W=8 (standalone)" "" onehot0_check "rtl/onehot0_check.v"
  ys_generic "priority_encoder N=3" "" priority_encoder "rtl/priority_encoder.v"
  ys_synth   "priority_encoder N=3" "" priority_encoder "rtl/priority_encoder.v"
  ys_generic "priority_chain_nonmutex N=3 (fault contrast)" "" priority_chain_nonmutex "rtl/priority_chain_nonmutex.v"
  ys_synth   "priority_chain_nonmutex N=3 (fault contrast)" "" priority_chain_nonmutex "rtl/priority_chain_nonmutex.v"

  echo "---- iverilog + vvp ----"
  iverilog -g2005 -Wall -o results/tb_onehot_multiway_decoder.vvp \
    rtl/onehot0_check.v rtl/onehot_decoder.v rtl/priority_encoder.v rtl/priority_chain_nonmutex.v \
    tb/tb_onehot_multiway_decoder.v
  vvp results/tb_onehot_multiway_decoder.vvp +VEC=vectors/onehot_decoder_vectors.txt
} 2>&1 | tee "$LOG"

grep -q '^RESULT=PASS' "$LOG"
