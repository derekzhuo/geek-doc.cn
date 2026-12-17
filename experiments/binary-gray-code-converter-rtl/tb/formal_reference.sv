// Independent formal references: explicit bit slices and prefix reductions.
module bin2gray_ref #(
    parameter integer WIDTH = 4
) (
    input  logic [WIDTH-1:0] bin,
    output logic [WIDTH-1:0] gray
);
    genvar i;
    generate
        for (i = 0; i < WIDTH-1; i = i + 1) begin : g_adjacent_xor
            assign gray[i] = bin[i] ^ bin[i+1];
        end
    endgenerate
    assign gray[WIDTH-1] = bin[WIDTH-1];
endmodule

module gray2bin_ref #(
    parameter integer WIDTH = 4
) (
    input  logic [WIDTH-1:0] gray,
    output logic [WIDTH-1:0] bin
);
    genvar i;
    generate
        for (i = 0; i < WIDTH; i = i + 1) begin : g_prefix_reduction
            assign bin[i] = ^gray[WIDTH-1:i];
        end
    endgenerate
endmodule
