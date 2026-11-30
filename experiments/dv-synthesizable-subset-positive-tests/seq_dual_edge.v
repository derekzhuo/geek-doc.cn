`timescale 1ns/1ps
module seq_dual_edge (
    input  wire       clk,
    input  wire       en,
    output reg  [3:0] count
);
    always @(posedge clk or negedge clk) begin
        if (en)
            count <= count + 4'd1;
    end
endmodule
