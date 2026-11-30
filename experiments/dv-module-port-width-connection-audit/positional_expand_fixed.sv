module positional_expand_fixed (
    input  wire [3:0] narrow,
    output wire [7:0] result
);
    port_width_leaf u_leaf ({4'b0000, narrow}, result);
endmodule
