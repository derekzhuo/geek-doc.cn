module implicit_expand_broken (
    input  wire [3:0] narrow,
    output wire [7:0] result
);
    assign implicit_bus = narrow;
    port_width_leaf u_leaf (
        .data_in  (implicit_bus),
        .data_out (result)
    );
endmodule
