// Private leaf module used only by top_a.
module mod_a (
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
      acc <= shared_pkg::pkg_add(acc, x); // TAG_MOD_A: private-module toggle point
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
