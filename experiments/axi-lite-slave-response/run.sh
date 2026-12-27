#!/usr/bin/env bash
# 一键复跑：Verilator lint -> Yosys 通用单元统计 -> iverilog 仿真
# （定向握手/响应时机/错误解码/零 READY 反压/背靠背 -> 3000 拍随机反压 -> 阴性对照）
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
  verilator --lint-only -Wall -Wno-fatal --top-module axi_lite_slave_resp rtl/axi_lite_slave_resp.v
  verilator --lint-only -Wall -Wno-fatal --top-module bad_resp_early_b rtl/bad_resp_early_b.v
  echo "VERILATOR_LINT=PASS"

  echo "---- yosys generic cells: axi_lite_slave_resp ----"
  yosys -p "read_verilog rtl/axi_lite_slave_resp.v; hierarchy -top axi_lite_slave_resp; proc; opt; stat" 2>&1 | last_stat

  echo "---- iverilog + vvp ----"
  iverilog -g2005 -Wall -o results/tb_axi_lite_slave_resp.vvp \
    rtl/axi_lite_slave_resp.v rtl/bad_resp_early_b.v \
    tb/tb_axi_lite_slave_resp.v
  vvp results/tb_axi_lite_slave_resp.vvp
} 2>&1 | tee "$LOG"

grep -q '^RESULT=PASS' "$LOG"
