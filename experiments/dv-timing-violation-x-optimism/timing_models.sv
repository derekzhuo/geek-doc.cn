`timescale 1ns/1ps

module timing_capture #(
  parameter integer MODEL = 0
) (
  input  wire clk,
  input  wire d,
  output reg  q
);
  time last_d_change = 0;
  integer random_start;
  integer seed = 32'h4d595df4;

  initial begin
    q = 1'b0;
    random_start = $urandom(seed);
  end

  always @(d) begin
    last_d_change = $time;
  end

  always @(posedge clk) begin
    if (($time - last_d_change) < 2) begin
      case (MODEL)
        0: q <= q;
        1: q <= 1'bx;
        default: q <= $urandom_range(1, 0);
      endcase
    end else begin
      q <= d;
    end
  end
endmodule

module optimistic_consumer (
  input  wire captured,
  output reg  grant
);
  always @* begin
    if (captured) begin
      grant = 1'b1;
    end else begin
      grant = 1'b0;
    end
  end
endmodule
