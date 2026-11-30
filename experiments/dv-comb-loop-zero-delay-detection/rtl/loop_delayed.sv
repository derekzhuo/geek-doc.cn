`timescale 1ns/1ps
module loop_delayed (
    input  wire enable,
    output wire a,
    output wire b
);
    // Two inverters remain cyclic, but each assignment advances simulation time.
    assign #2 a = enable ? ~b : 1'b0;
    assign #2 b = a;
endmodule
