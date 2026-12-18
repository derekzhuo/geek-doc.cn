`timescale 1ns/1ps
module force_demo (
    input  wire clk,
    input  wire rst_n,
    input  wire d,
    input  wire driver,
    output reg  q,
    output wire w
);
    assign w = driver;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            q <= 1'b0;
        else
            q <= d;
    end
endmodule
