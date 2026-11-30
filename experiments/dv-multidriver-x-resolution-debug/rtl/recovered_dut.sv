module recovered_dut(
  input  logic a,
  input  logic b,
  output logic y
);
  assign y = a ^ b;
endmodule
