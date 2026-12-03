module top #(parameter N=128, W=32) (
  input  logic        clk,
  input  logic        rst_n,
  input  logic [3:0]  op,
  output logic [63:0] checksum,
  output logic [W-1:0] last_out
);
  logic [W-1:0] a [N];
  logic [W-1:0] b [N];
  logic [W-1:0] o [N];
  logic [63:0]  acc [N];

  genvar i;
  generate
    for (i = 0; i < N; i++) begin : g_worker
      assign a[i] = 32'h9E3779B9 ^ (i * 32'h01000193) ^ {16'd0, i[15:0]};
      assign b[i] = 32'h85EBCA6B ^ (i * 32'hC2B2AE35) ^ {i[15:0], 16'd0};
      worker #(.W(W)) u_worker (
        .clk(clk), .rst_n(rst_n), .in_a(a[i]), .in_b(b[i]),
        .op(op + i[3:0]), .out(o[i]), .acc(acc[i])
      );
    end
  endgenerate

  logic [63:0] fold;
  always_comb begin
    fold = '0;
    for (int k = 0; k < N; k++) fold = fold ^ acc[k] ^ {32'd0, o[k]};
  end
  assign checksum = fold;
  assign last_out = o[N-1];
endmodule
