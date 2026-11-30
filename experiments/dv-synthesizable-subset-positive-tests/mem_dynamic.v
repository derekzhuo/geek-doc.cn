`timescale 1ns/1ps
module mem_dynamic (
    input  wire       clk,
    input  wire       we,
    input  wire [1:0] waddr,
    input  wire [7:0] wdata,
    input  wire [1:0] raddr,
    output wire [7:0] rdata
);
    reg [7:0] mem [];
    always @(posedge clk) begin
        if (we)
            mem[waddr] <= wdata;
    end
    assign rdata = mem[raddr];
endmodule
