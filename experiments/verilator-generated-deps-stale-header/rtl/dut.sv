// DPI design for the stale generated-header experiment.
// The DPI prototype lives only here; Verilator emits Vdut__Dpi.h from it.
module dut (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] a,
    input  logic [31:0] b,
    output logic [31:0] result
);

    `include "params.svh"

    import "DPI-C" function int dpi_add32(input int a, input int b);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            result <= 32'd0;
        else
            result <= dpi_add32(a, b) + EXTRA_BIAS;
    end

endmodule
