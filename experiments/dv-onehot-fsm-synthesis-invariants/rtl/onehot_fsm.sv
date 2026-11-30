`timescale 1ns/1ps

module onehot_fsm #(
    parameter integer STATE_W = 3
) (
    input  wire clk,
    input  wire rst,
    input  wire start,
    input  wire finish,
    input  wire ack,
`ifdef FORMAL
    input  wire inject_valid,
    input  wire [STATE_W-1:0] inject_state,
`endif
    output reg  busy,
    output reg  done
`ifdef FORMAL
    , output wire [STATE_W-1:0] state_obs
`endif
);
    localparam [STATE_W-1:0] IDLE = {{(STATE_W-1){1'b0}}, 1'b1};
    localparam [STATE_W-1:0] RUN  = {{(STATE_W-2){1'b0}}, 2'b10};
    localparam [STATE_W-1:0] DONE = {{(STATE_W-3){1'b0}}, 3'b100};

    reg [STATE_W-1:0] state;
    reg [STATE_W-1:0] next_state;

`ifdef FORMAL
    assign state_obs = state;
`endif

    always @* begin
        next_state = state;
        case (state)
            IDLE: if (start)  next_state = RUN;
            RUN:  if (finish) next_state = DONE;
            DONE: if (ack)    next_state = IDLE;
            default: begin
`ifdef FAULTY_DEFAULT
                next_state = state;
`else
                next_state = IDLE;
`endif
            end
        endcase
    end

    always @(posedge clk) begin
`ifdef FORMAL
        if (inject_valid)
            state <= inject_state;
        else
`endif
        if (rst)
            state <= IDLE;
        else
            state <= next_state;
    end

    always @* begin
        busy = 1'b0;
        done = 1'b0;
        case (state)
            RUN:  busy = 1'b1;
            DONE: done = 1'b1;
            default: begin
                busy = 1'b0;
                done = 1'b0;
            end
        endcase
    end
endmodule
