// Deliberate lint probes: each construct behaves differently depending on
// the signed / unsigned and 8-bit / 9-bit configuration. Kept in a separate
// file so the main design stays warning-clean and the matrix log isolates
// which warning belongs to which construct.
module lint_probes #(
    parameter int WIDTH = 8,
    parameter bit IS_SIGNED = 0
) (
    input  logic [WIDTH-1:0]        u,
    input  logic signed [WIDTH-1:0] s,
    output logic [WIDTH-1:0]        truncated,
    output logic [WIDTH:0]          mixed_sum,
    output logic                    mixed_cmp
);

    logic [WIDTH:0] wide;

    // Probe 1: narrowing assignment -> WIDTHTRUNC in every configuration;
    // signedness cannot save a truncation.
    assign wide = {u, 1'b1};
    assign truncated = wide;

    // Probe 2: mixed signedness arithmetic. SystemVerilog promotes the whole
    // expression to unsigned as soon as one operand is unsigned. Verilator
    // 5.054 stays silent here even with -Wall, which is the point of the lab:
    // lint does not flag the semantic change, only simulation reveals it.
    assign mixed_sum = IS_SIGNED ? ($signed(u) + s) : (u + s);

    // Probe 3: mixed comparison under the same two configurations.
    always_comb begin
        mixed_cmp = IS_SIGNED ? ($signed(u) > s) : (u > s);
    end

endmodule
