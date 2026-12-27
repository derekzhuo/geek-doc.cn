#!/usr/bin/env bash
# 一键复跑：Verilator lint -> Yosys 通用单元统计 -> iverilog 仿真
# （定向写读/SLVERR/DECERR/SLOW 反压/主机侧反压/读写超时/晚到 B 不被吞/outstanding=1
#  -> 3000 拍随机混合正常与 SLOW 故障 + 随机 resp_allow）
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
  verilator --lint-only -Wall -Wno-fatal --top-module axi_lite_master_req rtl/axi_lite_master_req.v
  verilator --lint-only -Wall -Wno-fatal --top-module fault_slave_wrap \
    rtl/fault_slave_wrap.v rtl/axi_lite_slave_resp.v
  echo "VERILATOR_LINT=PASS"

  echo "---- yosys generic cells: axi_lite_master_req ----"
  yosys -p "read_verilog rtl/axi_lite_master_req.v; hierarchy -top axi_lite_master_req; proc; opt; stat" 2>&1 | last_stat

  echo "---- iverilog + vvp ----"
  iverilog -g2005 -Wall -o results/tb_axi_lite_master_req.vvp \
    rtl/axi_lite_master_req.v rtl/fault_slave_wrap.v rtl/axi_lite_slave_resp.v \
    tb/tb_axi_lite_master_req.v
  vvp results/tb_axi_lite_master_req.vvp
} 2>&1 | tee "$LOG"

grep -q '^RESULT=PASS' "$LOG"
