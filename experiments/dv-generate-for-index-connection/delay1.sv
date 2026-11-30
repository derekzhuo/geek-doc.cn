`timescale 1ns/1ps

module delay1 (
    input  wire clk,
    input  wire rst,
    input  wire din,
    output reg  q
);
    always @(posedge clk) begin
        if (rst)
            q <= 1'b0;
        else
            q <= din;
    end
endmodule
