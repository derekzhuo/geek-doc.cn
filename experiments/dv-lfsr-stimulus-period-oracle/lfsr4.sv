`timescale 1ns/1ps

module lfsr4 (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [3:0] init_state,
    input  wire       alt_tap,
    output reg  [3:0] q
);
    wire feedback;

`ifdef BUG_DROP_Q3_TAP
    assign feedback = q[0];
`else
    assign feedback = alt_tap ? (q[3] ^ q[1]) : (q[3] ^ q[0]);
`endif

    // q[0] is shifted out; feedback enters q[3].
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            q <= init_state;
        else
            q <= {feedback, q[3:1]};
    end
endmodule
