module worker #(parameter W=32) (
  input  logic          clk,
  input  logic          rst_n,
  input  logic [W-1:0]  in_a,
  input  logic [W-1:0]  in_b,
  input  logic [3:0]    op,
  output logic [W-1:0]  out,
  output logic [63:0]   acc
);
  logic [W-1:0] stage1, stage2, stage3;

  always_comb begin
    unique case (op)
      4'd0:    stage1 = in_a + in_b;
      4'd1:    stage1 = in_a - in_b;
      4'd2:    stage1 = in_a & in_b;
      4'd3:    stage1 = in_a | in_b;
      4'd4:    stage1 = in_a ^ in_b;
      4'd5:    stage1 = in_a << in_b[4:0];
      4'd6:    stage1 = in_a >> in_b[4:0];
      4'd7:    stage1 = $signed(in_a) >>> in_b[4:0];
      default: stage1 = in_a * in_b;
    endcase
    stage2 = stage1 ^ (stage1 << 7) ^ (stage1 >> 5) ^ {in_b[15:0], in_a[15:0]};
    stage3 = stage2 + (stage2 << 3) + in_a + (stage1 & in_b);
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      out <= '0;
      acc <= '0;
    end else begin
      out <= stage3;
      acc <= acc + {{32{stage3[W-1]}}, stage3};
    end
  end
endmodule
