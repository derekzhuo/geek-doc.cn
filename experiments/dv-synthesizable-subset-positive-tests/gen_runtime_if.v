`timescale 1ns/1ps
module gen_runtime_if (
    input  wire sel,
    input  wire a,
    input  wire b,
    output wire y
);
    generate
        if (sel) begin : choose_a
            assign y = a;
        end else begin : choose_b
            assign y = b;
        end
    endgenerate
endmodule
