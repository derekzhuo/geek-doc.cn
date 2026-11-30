module positional_expand_broken (
    input  wire [3:0] narrow,
    output wire [7:0] result
);
    port_width_leaf u_leaf (narrow, result);
endmodule
