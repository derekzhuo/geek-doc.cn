`timescale 1ns/1ps

// RISC-V 32 x 64-bit 寄存器堆：2 读 1 写，异步读 / 同步写（read-first）
// 复位策略：不复位 32x64 存储阵列，只保证 x0 读出恒零；写路径在 rst_n=0 时关闭。
// 这样综合后不会为 2048 个比特各插复位端，代价是上电后 x1~x31 的初值未定义。
module riscv_regfile_32x64 #(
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

  // rst_n=0 时写路径关闭；mem 本身不复位，见文件头说明
  always @(posedge clk) begin
    if (rst_n && we && (waddr != 5'd0))
      mem[waddr] <= wdata;
  end

  assign rdata1 = (raddr1 == 5'd0) ? {XLEN{1'b0}} : mem[raddr1];
  assign rdata2 = (raddr2 == 5'd0) ? {XLEN{1'b0}} : mem[raddr2];
endmodule
