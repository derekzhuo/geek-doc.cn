`timescale 1ns/1ps
module gen_parity (
    input  wire [3:0] data,
    output wire       parity
);
    wire [4:0] stage;
    assign stage[0] = 1'b0;
    genvar g;
    generate
        for (g = 0; g < 4; g = g + 1) begin : xor_stage
            assign stage[g+1] = stage[g] ^ data[g];
        end
    endgenerate
    assign parity = stage[4];
endmodule
