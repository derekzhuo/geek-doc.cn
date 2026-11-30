`timescale 1ns/1ps
module tb #(
  parameter integer W = 8,
  parameter integer DEPTH = 4,
  parameter integer ADDR_W = 2
);
  logic clk = 0;
  logic we = 0;
  logic [ADDR_W-1:0] waddr = 0;
  logic [W-1:0] wdata = 0;
  logic [ADDR_W-1:0] raddr = 0;
  logic [W-1:0] rdata;
  logic [W-1:0] expected [0:DEPTH-1];
  integer errors = 0;
  integer i;

  param_mem #(.W(W), .DEPTH(DEPTH), .ADDR_W(ADDR_W)) dut (
    .clk(clk), .we(we), .waddr(waddr), .wdata(wdata),
    .raddr(raddr), .rdata(rdata)
  );

  always #5 clk = ~clk;

  initial begin
    for (i = 0; i < DEPTH; i = i + 1) begin
      @(negedge clk);
      waddr = i;
      wdata = (3 * i + 1);
      expected[i] = wdata;
      we = 1;
      @(posedge clk);
      #1;
    end
    @(negedge clk);
    we = 0;
    for (i = 0; i < DEPTH; i = i + 1) begin
      raddr = i;
      #1;
      if (rdata !== expected[i]) begin
        $display("FUNCTION_MISMATCH index=%0d got=%h expected=%h", i, rdata, expected[i]);
        errors = errors + 1;
      end
    end
    if (errors == 0) begin
      $display("FUNCTION_PASS W=%0d DEPTH=%0d ADDR_W=%0d vectors=%0d errors=0", W, DEPTH, ADDR_W, 2 * DEPTH);
      $finish;
    end else begin
      $fatal(1, "functional mismatches=%0d", errors);
    end
  end
endmodule
