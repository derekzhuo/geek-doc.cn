`timescale 1ns/1ps

module sequence_detector_1101 (
    input  wire clk,
    input  wire rst_n,
    input  wire bit_in,
    output reg  detect
);
    localparam [1:0] S0 = 2'd0;
    localparam [1:0] S1 = 2'd1;
    localparam [1:0] S11 = 2'd2;
    localparam [1:0] S110 = 2'd3;

    reg [1:0] state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S0;
            detect <= 1'b0;
        end else begin
            detect <= (state == S110) && bit_in;
            case (state)
                S0: begin
                    if (bit_in)
                        state <= S1;
                    else
                        state <= S0;
                end
                S1: begin
                    if (bit_in)
                        state <= S11;
                    else
                        state <= S0;
                end
                S11: begin
                    if (bit_in)
                        state <= S11;
                    else
`ifdef BUG_S11_ZERO_FALLBACK
                        state <= S0;
`else
                        state <= S110;
`endif
                end
                S110: begin
                    if (bit_in)
                        state <= S1;
                    else
                        state <= S0;
                end
                default: begin
                    state <= S0;
                end
            endcase
        end
    end
endmodule
