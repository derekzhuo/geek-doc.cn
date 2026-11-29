`timescale 1ns/1ps

module tff_enable (
    input  logic clk,
    input  logic rst_n,
    input  logic en,
    output logic q
);
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)
      q <= 1'b0;
`ifdef BUG_IGNORE_ENABLE
    else
      q <= ~q;
`else
    else if (en)
      q <= ~q;
`endif
  end
endmodule
