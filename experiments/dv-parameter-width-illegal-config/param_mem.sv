`timescale 1ns/1ps
module param_mem #(
  parameter integer W = 8,
  parameter integer DEPTH = 4,
  parameter integer ADDR_W = 2
) (
  input  logic clk,
  input  logic we,
  input  logic [ADDR_W-1:0] waddr,
  input  logic [W-1:0] wdata,
  input  logic [ADDR_W-1:0] raddr,
  output logic [W-1:0] rdata
);
  logic [W-1:0] mem [0:DEPTH-1];

  initial begin
    if (W < 1) begin
      $display("CONFIG_REJECT reason=W_RANGE W=%0d DEPTH=%0d ADDR_W=%0d", W, DEPTH, ADDR_W);
      $fatal(1, "W must be at least 1");
    end else if (DEPTH < 1) begin
      $display("CONFIG_REJECT reason=DEPTH_RANGE W=%0d DEPTH=%0d ADDR_W=%0d", W, DEPTH, ADDR_W);
      $fatal(1, "DEPTH must be at least 1");
    end else if (ADDR_W < 1) begin
      $display("CONFIG_REJECT reason=ADDR_RANGE W=%0d DEPTH=%0d ADDR_W=%0d", W, DEPTH, ADDR_W);
      $fatal(1, "ADDR_W must be at least 1");
    end else if ((DEPTH > 1) && (ADDR_W < $clog2(DEPTH))) begin
      $display("CONFIG_REJECT reason=ADDR_CAPACITY W=%0d DEPTH=%0d ADDR_W=%0d REQUIRED=%0d", W, DEPTH, ADDR_W, $clog2(DEPTH));
      $fatal(1, "ADDR_W cannot address every entry");
    end
  end

  always_ff @(posedge clk) begin
    if (we)
      mem[waddr] <= wdata;
  end

  assign rdata = mem[raddr];
endmodule
