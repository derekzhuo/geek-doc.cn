#!/usr/bin/env bash
# 仅改变 OUT_REG，对完整双时钟 FIFO 做 generic 综合。
# 报告 cell/触发器资源；不把 generic 单元数量换算成 ns slack、fmax 或硅面积。
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT_DIR"

LOG_DIR=${1:-results}
BUILD_DIR=build/synth
mkdir -p "$LOG_DIR" "$BUILD_DIR"

for variant in direct registered; do
  if [[ "$variant" == direct ]]; then
    out_reg=0
  else
    out_reg=1
  fi

  top="top_${variant}"
  cat > "$BUILD_DIR/${top}.v" <<EOF
module ${top} (
  input wire wclk, input wire wrst_n, input wire winc,
  input wire [7:0] wdata, output wire wfull,
  input wire rclk, input wire rrst_n, input wire rinc,
  output wire [7:0] rdata, output wire rvalid, output wire rempty
);
  fifo_output_reg_variants #(
    .DATA_WIDTH(8), .ADDR_WIDTH(4), .OUT_REG(${out_reg})
  ) u_fifo (
    .wclk(wclk), .wrst_n(wrst_n), .winc(winc), .wdata(wdata), .wfull(wfull),
    .rclk(rclk), .rrst_n(rrst_n), .rinc(rinc), .rdata(rdata),
    .rvalid(rvalid), .rempty(rempty)
  );
endmodule
EOF

  yosys -p "read_verilog rtl/fifo_output_reg_variants.v $BUILD_DIR/${top}.v; hierarchy -check -top ${top}; synth -top ${top} -flatten; stat; check" \
    > "$LOG_DIR/synth-${variant}.log" 2>&1

  yosys -p "read_verilog rtl/fifo_output_reg_variants.v $BUILD_DIR/${top}.v; hierarchy -check -top ${top}; synth_ice40 -top ${top}; stat; check" \
    > "$LOG_DIR/synth-ice40-${variant}.log" 2>&1

  printf '%s: %s\n' "$variant" "$LOG_DIR/synth-${variant}.log"
done
