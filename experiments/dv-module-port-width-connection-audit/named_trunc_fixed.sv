module named_trunc_fixed (
    input  wire [15:0] wide,
    output wire [7:0]  result,
    output wire [7:0]  high_copy
);
    assign high_copy = wide[15:8];
    port_width_leaf u_leaf (
        .data_in  (wide[7:0]),
        .data_out (result)
    );
endmodule
