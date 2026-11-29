`timescale 1ns/1ps
`default_nettype none

module safe_fsm_watchdog #(
    parameter integer TIMEOUT_CYCLES = 4,
    parameter integer COUNT_W = $clog2(TIMEOUT_CYCLES + 1)
) (
    input  wire              clk,
    input  wire              rst_n,
    input  wire              start,
    input  wire              ack,
    output wire              busy,
    output wire              done,
    output reg               timeout,
    output wire [2:0]        state_o,
    output wire [COUNT_W-1:0] wait_count_o
);
    localparam [2:0] IDLE    = 3'b000;
    localparam [2:0] WAIT    = 3'b001;
    localparam [2:0] RECOVER = 3'b010;
    localparam [2:0] DONE    = 3'b011;

    reg [2:0] state;
    reg [COUNT_W-1:0] wait_count;

    assign state_o = state;
    assign wait_count_o = wait_count;
    assign busy = (state == WAIT);
    assign done = (state == DONE);

    always @(posedge clk) begin
        if (!rst_n) begin
            state      <= IDLE;
            wait_count <= {COUNT_W{1'b0}};
            timeout    <= 1'b0;
        end else begin
            timeout <= 1'b0;
            case (state)
                IDLE: begin
                    wait_count <= {COUNT_W{1'b0}};
                    if (start) begin
                        state      <= WAIT;
                        wait_count <= {COUNT_W{1'b0}};
                    end
                end
                WAIT: begin
                    if (ack) begin
                        state      <= DONE;
                        wait_count <= {COUNT_W{1'b0}};
                    end else if (wait_count >= TIMEOUT_CYCLES - 1) begin
                        state      <= RECOVER;
                        wait_count <= {COUNT_W{1'b0}};
                        timeout    <= 1'b1;
                    end else begin
                        wait_count <= wait_count + 1'b1;
                    end
                end
                RECOVER: begin
                    state      <= DONE;
                    wait_count <= {COUNT_W{1'b0}};
                end
                DONE: begin
                    state      <= IDLE;
                    wait_count <= {COUNT_W{1'b0}};
                end
                default: begin
                    state      <= RECOVER;
                    wait_count <= {COUNT_W{1'b0}};
                    timeout    <= 1'b1;
                end
            endcase
        end
    end
endmodule

`default_nettype wire
