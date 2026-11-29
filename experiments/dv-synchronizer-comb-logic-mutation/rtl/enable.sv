`timescale 1ns/1ps
module sync_dut (
    input  wire clk,
    input  wire rst_n,
    input  wire en,
    input  wire async_in,
    output wire sync_out
);
    reg sync1;
    reg sync2;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sync1 <= 1'b0;
            sync2 <= 1'b0;
        end else if (en) begin
            sync1 <= async_in;
            sync2 <= sync1;
        end
    end

    assign sync_out = sync2;
endmodule
