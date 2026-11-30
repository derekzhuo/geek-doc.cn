`timescale 1ns/1ps

module continuous_wire(input wire a, input wire b, output wire y);
  assign y = a ^ b;
endmodule

module procedural_comb(input wire a, input wire b, output reg y);
  always @* begin
    if (a)
      y = b;
    else
      y = ~b;
  end
`ifdef FAULT_REG_CONT
  assign y = 1'b0;
`endif
endmodule

module procedural_ff(input wire clk, input wire d, output reg q);
  always @(posedge clk)
    q <= d;
endmodule

module invalid_reg_continuous(input wire a, output reg y);
  assign y = a;
endmodule

module invalid_wire_procedural(input wire a, output wire y);
  always @* y = a;
endmodule

module multi_wire(input wire a, input wire b, output wire y);
  assign y = a;
  assign y = b;
endmodule

module multi_reg(input wire a, input wire b, output reg y);
  always @* y = a;
  always @* y = b;
endmodule
