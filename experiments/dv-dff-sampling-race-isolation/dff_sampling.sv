`timescale 1ns/1ps

module dff_sampling (
    input  wire clk,
    input  wire d,
    output reg  q
);
`ifdef BUG_SAMPLE_NEGEDGE
    always @(negedge clk) begin
        q <= d;
    end
`else
    always @(posedge clk) begin
        q <= d;
    end
`endif
endmodule
