`timescale 1ns/1ps

// Teaching model: ideal rising-edge capture, not a characterized cell.
module teaching_ff (
    input  logic clk,
    input  logic d,
    output logic q
);
    always @(posedge clk)
        q <= d;
endmodule
