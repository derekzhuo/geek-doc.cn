module lint_missing (
    input  logic a,
    input  logic b,
    output logic y
);
`ifdef FIX_SENSITIVITY
    always_comb y = a | b;
`else
    always @(a) y = a | b;
`endif
endmodule
