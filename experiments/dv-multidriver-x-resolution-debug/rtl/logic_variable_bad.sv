module logic_variable_bad(
  input  logic a,
  input  logic b,
  output logic y
);
  assign y = a;
  assign y = b;
endmodule
