`timescale 1ns/1ps

module handshake_counter (
    input  wire       clk,
    input  wire       rst,
    input  wire       valid,
    input  wire       ready,
    output reg  [7:0] count
);
    always @(posedge clk) begin
        if (rst)
            count <= 8'd0;
        else if (valid && ready)
            count <= count + 8'd1;
    end
endmodule
