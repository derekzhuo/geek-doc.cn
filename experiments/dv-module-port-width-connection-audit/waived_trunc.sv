module waived_trunc (
    input  wire [15:0] wide,
    output wire [7:0]  result,
    output wire [7:0]  high_copy
);
    assign high_copy = wide[15:8];
    // Reviewed boundary: only the low byte is payload; high_copy retains the other byte.
    /* verilator lint_off WIDTHTRUNC */
    port_width_leaf u_leaf (
        .data_in  (wide),
        .data_out (result)
    );
    /* verilator lint_on WIDTHTRUNC */
endmodule
