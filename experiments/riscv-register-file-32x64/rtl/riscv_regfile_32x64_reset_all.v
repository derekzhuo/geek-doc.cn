`timescale 1ns/1ps

// 对照变体：上电/复位时把整个 32x64 阵列清零，用于对比复位策略的触发器代价。
// 仅作面积对照，不用于 RISC-V 主实现。
module riscv_regfile_32x64_reset_all #(
  parameter integer XLEN = 64
)(
  input  wire             clk,
  input  wire             rst_n,
  input  wire             we,
  input  wire [4:0]       waddr,
  input  wire [XLEN-1:0]  wdata,
  input  wire [4:0]       raddr1,
  input  wire [4:0]       raddr2,
  output wire [XLEN-1:0]  rdata1,
  output wire [XLEN-1:0]  rdata2
);
  reg [XLEN-1:0] mem [0:31];
  integer i;

  always @(posedge clk) begin
    if (!rst_n) begin
      for (i = 0; i < 32; i = i + 1)
        mem[i] <= {XLEN{1'b0}};
    end else if (we && (waddr != 5'd0)) begin
      mem[waddr] <= wdata;
    end
  end

  assign rdata1 = (raddr1 == 5'd0) ? {XLEN{1'b0}} : mem[raddr1];
  assign rdata2 = (raddr2 == 5'd0) ? {XLEN{1'b0}} : mem[raddr2];
endmodule
