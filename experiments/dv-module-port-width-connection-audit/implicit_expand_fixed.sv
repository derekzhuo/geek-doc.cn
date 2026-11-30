module implicit_expand_fixed (
    input  wire [3:0] narrow,
    output wire [7:0] result
);
    wire [7:0] explicit_bus;
    assign explicit_bus = {4'b0000, narrow};
    port_width_leaf u_leaf (
        .data_in  (explicit_bus),
        .data_out (result)
    );
endmodule
