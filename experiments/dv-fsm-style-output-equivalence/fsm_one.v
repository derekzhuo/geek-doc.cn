`timescale 1ns/1ps

module fsm_one (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       req,
    input  wire       ack,
    output reg  [1:0] state,
    output reg        busy,
    output reg        done
);
    localparam [1:0] IDLE = 2'b00;
    localparam [1:0] WAIT = 2'b01;
    localparam [1:0] DONE = 2'b10;

    reg [1:0] next_state;

    // Single sequential process: calculate the boundary value, then commit
    // state and Moore outputs for that same next state.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            busy  <= 1'b0;
            done  <= 1'b0;
        end else begin
            next_state = state;
            case (state)
                IDLE:    if (req) next_state = WAIT;
                WAIT:    if (ack) next_state = DONE;
                DONE:    next_state = IDLE;
                default: next_state = IDLE;
            endcase
            state <= next_state;
            busy  <= (next_state == WAIT);
            done  <= (next_state == DONE);
        end
    end
endmodule
