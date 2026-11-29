`timescale 1ns/1ps

module lfsr4 (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [3:0] init_state,
    input  wire       alt_nonprimitive,
    output reg  [3:0] q
);
`ifdef BUG_INSERT_Q2_TAP
    wire primitive_feedback = q[3] ^ q[2] ^ q[0];
`else
    wire primitive_feedback = q[3] ^ q[0];
`endif
    wire feedback = alt_nonprimitive ? (q[3] ^ q[2] ^ q[0]) : primitive_feedback;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            q <= init_state;
        else
            q <= {feedback, q[3:1]};
    end
endmodule
