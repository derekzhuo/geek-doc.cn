// Top-level A: elaborates mod_a only.
module top_a (
  input  logic                  clk,
  input  logic                  rst_n,
  input  shared_pkg::data_t     x,
  output shared_pkg::data_t     y,
  output shared_pkg::state_e    state
);
  mod_a u_mod_a (.*);
endmodule
