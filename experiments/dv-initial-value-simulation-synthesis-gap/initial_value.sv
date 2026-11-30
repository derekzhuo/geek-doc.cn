`timescale 1ns/1ps

module initial_value (
    input  logic clk,
    input  logic d,
    output logic q
);
    initial q = 1'b1;

    always_ff @(posedge clk) begin
        q <= d;
    end
endmodule
