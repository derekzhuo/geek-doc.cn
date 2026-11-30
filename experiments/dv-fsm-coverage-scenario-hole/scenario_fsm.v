`timescale 1ns/1ps

module scenario_fsm (
    input  wire       clk,
    input  wire       rst,
    input  wire       start,
    input  wire       fail,
    input  wire       recover,
    input  wire       abort,
    input  wire       ack,
    input  wire       maintenance,
    output reg  [2:0] state
);
    localparam [2:0] IDLE     = 3'd0;
    localparam [2:0] BUSY     = 3'd1;
    localparam [2:0] FAIL1    = 3'd2;
    localparam [2:0] FAIL2    = 3'd3;
    localparam [2:0] RECOVER  = 3'd4;
    localparam [2:0] DONE     = 3'd5;

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
        end else begin
            case (state)
                IDLE: begin
                    if (maintenance)
                        state <= RECOVER;
                    else if (start)
                        state <= BUSY;
                end
                BUSY: begin
                    if (fail)
                        state <= FAIL1;
                    else
                        state <= DONE;
                end
                FAIL1: begin
                    if (fail)
                        state <= FAIL2;
                    else
                        state <= DONE;
                end
                FAIL2: begin
                    if (abort)
                        state <= IDLE;
                    else if (recover)
                        state <= RECOVER;
                end
                RECOVER: begin
                    if (fail)
                        state <= FAIL1;
                    else if (ack)
                        state <= DONE;
                end
                DONE: begin
                    if (ack)
                        state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
