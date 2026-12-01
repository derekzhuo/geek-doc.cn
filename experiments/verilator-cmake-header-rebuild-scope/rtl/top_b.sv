// Top-level B: elaborates mod_b only.
module top_b (
  input  logic                  clk,
  input  logic                  rst_n,
  input  shared_pkg::data_t     x,
  output shared_pkg::data_t     y,
  output shared_pkg::state_e    state
);
  mod_b u_mod_b (.*);
endmodule
