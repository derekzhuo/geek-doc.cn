// 叶子模块 crc8 的等价改写——valid 拉低时显式保持，
// 综合语义与原版一致，原有 testbench 应全部通过。
module crc8 #(parameter W = 8) (
  input  logic          clk,
  input  logic          rst_n,
  input  logic          valid,
  input  logic [W-1:0]  din,
  output logic [7:0]    crc
);
  localparam logic [7:0] POLY = 8'h07;
  logic [7:0] v;
  int i;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) crc <= 8'h00;
    else if (!valid) crc <= crc;
    else begin
      v = crc ^ din[7:0];
      for (i = 0; i < 8; i++) begin
        if (v[7]) v = (v << 1) ^ POLY;
        else      v = (v << 1);
      end
      crc <= v;
    end
  end
endmodule
