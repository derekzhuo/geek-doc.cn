module param_dut #(
  parameter int BASE   = 32'h0000_1000,
  parameter int STRIDE = 4,
  parameter int COUNT  = 4
) (
  output logic [31:0] addr0,
  output logic [31:0] addr1,
  output logic [31:0] addr2,
  output logic [31:0] addr3
);
  always_comb begin
    addr0 = BASE;
    addr1 = BASE + STRIDE;
    addr2 = BASE + 2 * STRIDE;
    addr3 = (COUNT > 3) ? BASE + 3 * STRIDE : 32'hffff_ffff;
  end
endmodule
