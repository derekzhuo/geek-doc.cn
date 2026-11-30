module named_expand_broken (
    input  wire [3:0] narrow,
    output wire [7:0] result
);
    port_width_leaf u_leaf (
        .data_in  (narrow),
        .data_out (result)
    );
endmodule
