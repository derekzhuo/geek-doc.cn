`timescale 1ns/1ps

module comb_complete (
    input  wire d,
    input  wire en,
    output reg  q
);
    always @* begin
        if (en)
            q = d;
        else
            q = ~d;
    end
endmodule

module latch_level (
    input  wire d,
    input  wire en,
    output reg  q
);
    always @* begin
        if (en)
            q <= d;
    end
endmodule

module latch_bad_posedge (
    input  wire d,
    input  wire en,
    output reg  q
);
    always @(posedge en) begin
        if (en)
            q <= d;
    end
endmodule

module ff_posedge (
    input  wire d,
    input  wire clk,
    output reg  q
);
    always @(posedge clk) begin
        q <= d;
    end
endmodule
