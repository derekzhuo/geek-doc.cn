module dut_top (
  input  logic        clk,
  input  logic        rst_n,
  input  logic [7:0]  op,
  input  logic [7:0]  a,
  input  logic [7:0]  b,
  input  logic        fpush,
  input  logic        fpop,
  input  logic        cvalid,
  output logic [7:0]  alu_y,
  output logic        alu_zero,
  output logic [7:0]  fifo_dout,
  output logic        fifo_full,
  output logic        fifo_empty,
  output logic [7:0]  crc_out
);
  alu   u_alu  (.clk, .rst_n, .op, .a, .b, .y(alu_y), .zero(alu_zero));
  sync_fifo u_fifo (.clk, .rst_n, .push(fpush), .pop(fpop), .din(a),
                    .dout(fifo_dout), .full(fifo_full), .empty(fifo_empty));
  crc8  u_crc  (.clk, .rst_n, .valid(cvalid), .din(b), .crc(crc_out));
endmodule
