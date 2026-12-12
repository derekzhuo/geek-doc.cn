// 32-bit ALU. Two opcodes route through DPI-C functions implemented in the
// dpi/ layer, so the design genuinely depends on external C++ symbols.
module mod_alu (
    input  logic [31:0] a,
    input  logic [31:0] b,
    input  logic [2:0]  op,
    output logic [31:0] y,
    output logic        z
);
    import "DPI-C" function int dpi_bank0_mix(input int a, input int b);
    import "DPI-C" function int dpi_bank1_rot(input int a);
    import "DPI-C" function int dpi_bank2_clip(input int a, input int lim);

    always_comb begin
        unique case (op)
            3'h0: y = a + b;
            3'h1: y = a - b;
            3'h2: y = a & b;
            3'h3: y = a | b;
            3'h4: y = a ^ b;
            3'h5: y = (a << b[4:0]);
            3'h6: y = dpi_bank1_rot(a);
            3'h7: y = dpi_bank2_clip(dpi_bank0_mix(a, b), 24);
            default: y = 32'h0;
        endcase
        z = (y == 32'h0);
    end
endmodule
