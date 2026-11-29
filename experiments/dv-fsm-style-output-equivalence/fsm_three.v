`timescale 1ns/1ps

module fsm_three (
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

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            state <= IDLE;
        else
            state <= next_state;
    end

    always @* begin
        next_state = state;
        case (state)
            IDLE:    if (req) next_state = WAIT;
            WAIT:    if (ack) next_state = DONE;
            DONE:    next_state = IDLE;
            default: next_state = IDLE;
        endcase
    end

    always @* begin
        busy = 1'b0;
        done = 1'b0;
        case (state)
            WAIT: busy = 1'b1;
            DONE: done = 1'b1;
            default: begin
                busy = 1'b0;
                done = 1'b0;
            end
        endcase
    end
endmodule
