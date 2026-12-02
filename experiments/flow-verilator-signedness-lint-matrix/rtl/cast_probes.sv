// Explicit-cast probes: $signed / $unsigned change how the same net takes
// part in an expression. Lint behavior is compared against lint_probes.sv,
// which relies on implicit signedness.
module cast_probes #(
    parameter int WIDTH = 8,
    parameter bit IS_SIGNED = 0
) (
    input  logic [WIDTH-1:0]        u,
    input  logic signed [WIDTH-1:0] s,
    output logic signed [WIDTH:0]   via_signed,
    output logic        [WIDTH:0]   via_unsigned,
    output logic                    cmp_after_cast
);

    // Case 5: explicit $signed on an unsigned net before widening.
    assign via_signed = $signed(u);

    // Case 6: explicit $unsigned on a signed net.
    assign via_unsigned = $unsigned(s);

    // A comparison that is only well defined after the cast is explicit.
    // IS_SIGNED switches the operand ordering so the parameter is live.
    assign cmp_after_cast = IS_SIGNED ? ($signed(u) < s) : (u < $unsigned(s));

endmodule
