#!/usr/bin/env bash
# 一键复跑：Verilator lint -> Yosys 通用单元统计 -> iverilog 仿真
# （定向指针、同负载、突发、指针卡死阴性对照；轮询与固定优先级同激励对照）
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
  verilator --lint-only -Wall -Wno-fatal --top-module round_robin_arbiter rtl/round_robin_arbiter.v
  verilator --lint-only -Wall -Wno-fatal --top-module bad_rr_stuck_pointer rtl/bad_rr_stuck_pointer.v
  verilator --lint-only -Wall -Wno-fatal --top-module fixed_priority_arbiter rtl/fixed_priority_arbiter.v
  echo "VERILATOR_LINT=PASS"

  echo "---- yosys generic cells: round_robin_arbiter N=4 ----"
  yosys -p "read_verilog rtl/round_robin_arbiter.v; hierarchy -top round_robin_arbiter; proc; opt; stat" 2>&1 | last_stat

  echo "---- iverilog + vvp ----"
  iverilog -g2005 -Wall -o results/tb_round_robin_arbiter.vvp \
    rtl/round_robin_arbiter.v rtl/bad_rr_stuck_pointer.v rtl/fixed_priority_arbiter.v \
    tb/tb_round_robin_arbiter.v
  vvp results/tb_round_robin_arbiter.vvp
} 2>&1 | tee "$LOG"

grep -q '^RESULT=PASS' "$LOG"
