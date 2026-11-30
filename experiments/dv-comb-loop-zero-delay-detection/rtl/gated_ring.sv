`timescale 1ns/1ps
module gated_ring (
    input  wire enable,
    output wire n1,
    output wire n2,
    output wire n3
);
    // Three delayed inversions form a ring only while enable is asserted.
    assign #1 n1 = ~(enable & n3);
    assign #1 n2 = ~n1;
    assign #1 n3 = ~n2;
endmodule
