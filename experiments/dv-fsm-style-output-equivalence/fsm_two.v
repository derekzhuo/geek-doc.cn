`timescale 1ns/1ps

module fsm_two (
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

    // Two-process style: one state register plus one combined
    // next-state/output combinational process.
    always @* begin
        next_state = state;
        busy = 1'b0;
        done = 1'b0;
        case (state)
            IDLE: begin
                if (req) next_state = WAIT;
            end
            WAIT: begin
                busy = 1'b1;
                if (ack) next_state = DONE;
            end
            DONE: begin
                done = 1'b1;
                next_state = IDLE;
            end
            default: next_state = IDLE;
        endcase
    end
endmodule
