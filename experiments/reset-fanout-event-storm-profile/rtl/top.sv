module top #(
    parameter int N = 4096
) (
    input  wire        clk,
    input  wire        rst,
    output logic [31:0] checksum,
    output wire [31:0] update_count
);
  reg [31:0] state[0:N-1];
  reg [31:0] lfsr_q;
  reg [31:0] update_count_q;

  always @(posedge clk) begin
    if (rst) begin
      lfsr_q <= 32'h1234_5678;
      update_count_q <= 32'd0;
      for (int i = 0; i < N; i++) begin
        state[i] = i ^ 32'h9e37_79b9;
      end
    end else begin
      automatic int cycle_updates = 0;
      lfsr_q <= lfsr_q ^ (lfsr_q << 13) ^ (lfsr_q >> 17) ^ (lfsr_q << 5);
      for (int j = 0; j < N / 32; j++) begin
        automatic int i = j * 32;
        state[i] = state[i] + lfsr_q + i;
        cycle_updates++;
      end
      update_count_q <= update_count_q + cycle_updates;
    end
  end

  always_comb begin
    logic [31:0] x;
    x = 32'd0;
    for (int i = 0; i < N; i++) begin
      x = x ^ state[i];
    end
    checksum = x;
  end

  assign update_count = update_count_q;
endmodule
