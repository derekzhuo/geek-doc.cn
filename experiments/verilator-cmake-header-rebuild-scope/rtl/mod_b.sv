// Private leaf module used only by top_b.
module mod_b (
  input  logic                  clk,
  input  logic                  rst_n,
  input  shared_pkg::data_t     x,
  output shared_pkg::data_t     y,
  output shared_pkg::state_e    state
);
  shared_pkg::data_t  acc;
  shared_pkg::state_e st;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      acc <= '0;
      st  <= shared_pkg::S_IDLE;
    end else begin
      acc <= acc ^ x; // xor accumulation, intentionally different from mod_a
      case (st)
        shared_pkg::S_IDLE: st <= shared_pkg::S_RUN;
        shared_pkg::S_RUN:  st <= shared_pkg::S_DONE;
        default:             st <= shared_pkg::S_RUN;
      endcase
    end
  end

  assign y     = acc;
  assign state = st;
endmodule
