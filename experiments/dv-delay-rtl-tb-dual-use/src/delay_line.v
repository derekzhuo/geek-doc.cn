`timescale 1ns/1ps

module delay_line (
    input  wire clk,
    input  wire start,
    output reg  flag
);
    initial begin
        flag = 1'b0;
    end

    always @(posedge clk) begin
        if (start) begin
            flag <= 1'b1;
            #20 flag <= 1'b0;
        end
    end
endmodule
