`timescale 1ns/1ps

module xor_core (
  input  wire [7:0] a,
  input  wire [7:0] b,
  output wire [7:0] y
);
  assign y = a ^ b;
  initial $display("ELAB_CORE path=%m kind=xor");
endmodule

module add_core (
  input  wire [7:0] a,
  input  wire [7:0] b,
  output wire [7:0] y
);
  assign y = a + b;
  initial $display("ELAB_CORE path=%m kind=add");
endmodule

module config_top #(
  parameter integer USE_ADD = 0
) (
  input  wire [7:0] a,
  input  wire [7:0] b,
  output wire [7:0] y
);
`ifdef CFG_MASK_A
  wire [7:0] selected_a = a & 8'h0f;
  initial $display("PREPROCESS_MASK enabled=1");
`else
  wire [7:0] selected_a = a;
  initial $display("PREPROCESS_MASK enabled=0");
`endif

`ifdef CFG_UNKNOWN_CORE
  unknown_config_core u_bad (.a(selected_a), .b(b), .y(y));
`else
  generate
    if (USE_ADD != 0) begin : g_add
      add_core u_core (.a(selected_a), .b(b), .y(y));
    end else begin : g_xor
      xor_core u_core (.a(selected_a), .b(b), .y(y));
    end
  endgenerate
`endif
endmodule
