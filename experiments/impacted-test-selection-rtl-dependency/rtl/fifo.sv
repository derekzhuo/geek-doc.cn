module sync_fifo #(
  parameter DEPTH = 4,
  parameter W     = 8
) (
  input  logic          clk,
  input  logic          rst_n,
  input  logic          push,
  input  logic          pop,
  input  logic [W-1:0]  din,
  output logic [W-1:0]  dout,
  output logic          full,
  output logic          empty
);
  import types_pkg::data_t;
  localparam AW = (DEPTH <= 1) ? 1 : $clog2(DEPTH);
  data_t mem [DEPTH];
  logic [AW:0] wptr, rptr;

  assign full  = (wptr[AW] != rptr[AW]) && (wptr[AW-1:0] == rptr[AW-1:0]);
  assign empty = (wptr == rptr);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) wptr <= '0;
    else if (push && !full) wptr <= wptr + 1'b1;
  end

  always_ff @(posedge clk) begin
    if (push && !full) mem[wptr[AW-1:0]] <= din;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) rptr <= '0;
    else if (pop && !empty) rptr <= rptr + 1'b1;
  end

  assign dout = mem[rptr[AW-1:0]];
endmodule
