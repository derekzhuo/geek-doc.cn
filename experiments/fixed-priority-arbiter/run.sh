#!/usr/bin/env bash
# 一键复跑：Verilator lint -> Yosys 通用单元统计 -> iverilog 仿真（定向 + 随机 + 饥饿 + 阴性对照）
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p results
LOG=results/run1.log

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

{
  echo '$ bash run.sh'
  echo "DATE $(date +%F)"
  echo "PLATFORM $(uname -s) $(uname -m)"
  iverilog -V 2>&1 | sed -n '1p' | sed 's/^/IVERILOG /'
  verilator --version | sed 's/^/VERILATOR /'
  yosys -V | sed 's/^/YOSYS /'

  echo "---- verilator lint-only ----"
  verilator --lint-only -Wall -Wno-fatal --top-module fixed_priority_arbiter rtl/fixed_priority_arbiter.v
  verilator --lint-only -Wall -Wno-fatal --top-module bad_arbiter_multi_grant rtl/bad_arbiter_multi_grant.v
  echo "VERILATOR_LINT=PASS"

  echo "---- yosys generic cells: fixed_priority_arbiter N=4 ----"
  yosys -p "read_verilog rtl/fixed_priority_arbiter.v; hierarchy -top fixed_priority_arbiter; proc; opt; stat" 2>&1 | last_stat

  echo "---- iverilog + vvp ----"
  iverilog -g2005 -Wall -o results/tb_fixed_priority_arbiter.vvp \
    rtl/fixed_priority_arbiter.v rtl/bad_arbiter_multi_grant.v tb/tb_fixed_priority_arbiter.v
  vvp results/tb_fixed_priority_arbiter.vvp
} 2>&1 | tee "$LOG"

grep -q '^RESULT=PASS' "$LOG"
