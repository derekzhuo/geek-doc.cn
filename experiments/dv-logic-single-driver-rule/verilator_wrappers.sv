`timescale 1ns/1ps

module verilator_baseline_wrapper(
  input  logic a,
  input  logic b,
  output logic cont_y,
  output logic proc_y,
  output wire logic resolved_y,
  output logic undriven_y
);
  logic undriven;
  single_cont u_cont(.a(a), .b(b), .y(cont_y));
  single_proc u_proc(.a(a), .b(b), .y(proc_y));
  dual_wire_logic u_wire(.a(a), .b(b), .y(resolved_y));
  assign undriven_y = undriven;
endmodule

module verilator_recovered_wrapper(
  input  logic a,
  input  logic b,
  output logic dual_y,
  output logic mixed_y
);
  dual_cont u_dual(.a(a), .b(b), .y(dual_y));
  mixed_cont_proc u_mixed(.a(a), .b(b), .y(mixed_y));
endmodule
