`timescale 1ns/1ps

module shift_register #(
  parameter integer N = 4
) (
  input  wire clk,
  input  wire rst_n,
  input  wire din,
  output wire dout
);
  reg [N-1:0] q;
  integer i;

  initial begin
    if (N < 1)
      $fatal(1, "N must be at least 1");
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      q <= {N{1'b0}};
    end else begin
`ifdef BUG_SWAP_FIRST_TWO
      if (N >= 2) begin
        // Mutant: swap the din and q[0] sources at the first two stages.
        q[0] <= q[0];
        q[1] <= din;
        for (i = 2; i < N; i = i + 1)
          q[i] <= q[i-1];
      end else begin
        q[0] <= din;
      end
`else
      q[0] <= din;
      for (i = 1; i < N; i = i + 1)
        q[i] <= q[i-1];
`endif
    end
  end

  assign dout = q[N-1];
endmodule
