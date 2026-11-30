`timescale 1ns/1ps

module single_cont(
  input  logic a,
  input  logic b,
  output logic y
);
  assign y = a ^ b;
endmodule

module single_proc(
  input  logic a,
  input  logic b,
  output logic y
);
  always_comb begin
    y = a ^ b;
  end
endmodule

module dual_cont(
  input  logic a,
  input  logic b,
  output logic y
);
`ifdef INJECT_DUAL_CONT
  assign y = a;
  assign y = b;
`else
  assign y = a ^ b;
`endif
endmodule

module mixed_cont_proc(
  input  logic a,
  input  logic b,
  output logic y
);
`ifdef INJECT_MIXED
  assign y = a;
  always_comb begin
    y = b;
  end
`else
  always_comb begin
    y = a ^ b;
  end
`endif
endmodule

// The data type is still four-state logic, but the net kind is wire.
// Multiple continuous drivers are resolved instead of being a variable error.
module dual_wire_logic(
  input  logic a,
  input  logic b,
  output wire logic y
);
  assign y = a;
  assign y = b;
endmodule
