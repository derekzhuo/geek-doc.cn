`timescale 1ns/1ps

module fsm #(
  parameter integer WIDTH = 2,
  parameter logic [WIDTH-1:0] IDLE = {WIDTH{1'b0}},
  parameter logic [WIDTH-1:0] RUN  = {{(WIDTH-1){1'b0}}, 1'b1},
  parameter logic [WIDTH-1:0] DONE = {{(WIDTH-2){1'b0}}, 2'b10}
) (
  input  logic clk,
  input  logic rst,
  input  logic start,
  input  logic finish,
  input  logic ack,
  output logic busy,
  output logic done
);
  logic [WIDTH-1:0] state;
  logic [WIDTH-1:0] next_state;

  always_comb begin
    next_state = state;
    case (state)
      IDLE: begin
        if (start)
          next_state = RUN;
      end
      RUN: begin
        if (finish)
          next_state = DONE;
      end
      DONE: begin
        if (ack)
          next_state = IDLE;
      end
      default: begin
`ifdef FAULTY_DEFAULT
        next_state = state;
`else
        next_state = IDLE;
`endif
      end
    endcase
  end

  always_ff @(posedge clk) begin
    if (rst)
      state <= IDLE;
    else
      state <= next_state;
  end

  always_comb begin
    busy = (state == RUN);
    done = (state == DONE);
  end
endmodule
