`timescale 1ns/1ps

// Ideal level-sensitive latch: any nonzero enable high interval is transparent.
module latch_comb_enable (
    input  wire d,
    input  wire en,
    input  wire rst_n,
    output reg  q
);
    always_latch begin
        if (!rst_n)
            q <= 1'b0;
        else if (en)
            q <= d;
    end
endmodule

// Teaching model of an inertially delayed enable, not synthesizable delay logic.
module latch_filtered_enable #(
    parameter integer FILTER_DELAY = 4,
    parameter integer BYPASS_FILTER = 0
) (
    input  wire d,
    input  wire en,
    input  wire rst_n,
    output reg  q,
    output wire en_internal
);
    wire en_delayed;
    assign #FILTER_DELAY en_delayed = en;
    assign en_internal = BYPASS_FILTER ? en : en_delayed;

    always_latch begin
        if (!rst_n)
            q <= 1'b0;
        else if (en_internal)
            q <= d;
    end
endmodule
