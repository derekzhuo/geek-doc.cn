package fsm_types;
  typedef enum logic [2:0] {
    IDLE = 3'd0,
    LOAD = 3'd1,
    RUN  = 3'd3,
    DONE = 3'd2
  } state_t;
endpackage

module enum_fsm (
  input  logic clk,
  input  logic rst_n,
  input  logic advance,
  input  logic inject_valid,
  input  logic [2:0] inject_value,
  output logic busy,
  output logic done,
  output logic [2:0] state_o
);
  import fsm_types::*;
  state_t state, next_state;

  always_comb begin
    next_state = state;
    case (state)
      IDLE: if (advance) next_state = LOAD;
      LOAD: if (advance) next_state = RUN;
      RUN:  if (advance) next_state = DONE;
      DONE: if (advance) next_state = IDLE;
      default: begin
`ifdef BUG_NO_RECOVERY
        next_state = state;
`else
        next_state = IDLE;
`endif
      end
    endcase
  end

  always_ff @(posedge clk) begin
    if (!rst_n)
      state <= IDLE;
    else if (inject_valid)
      state <= state_t'(inject_value);
    else
      state <= next_state;
  end

  assign state_o = state;

`ifdef VERILATOR
  wire illegal = !(state inside {IDLE, LOAD, RUN, DONE});
  property recover_after_illegal;
    @(posedge clk) disable iff (!rst_n)
      illegal |=> (state == IDLE && !busy && !done);
  endproperty
  assert property (recover_after_illegal)
    else $fatal(1, "SVA_RECOVERY_FAILED state=%b", state);
`endif

  // Output decode is deliberately independent of next-state recovery.
  always_comb begin
    busy  = 1'b0;
    done  = 1'b0;
    case (state)
      LOAD, RUN: busy = 1'b1;
      DONE:      done = 1'b1;
      default:   begin busy = 1'b0; done = 1'b0; end
    endcase
  end
endmodule
