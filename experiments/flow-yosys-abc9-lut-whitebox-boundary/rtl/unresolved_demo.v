module unresolved_demo (
    input  wire [1:0] a,
    output wire [1:0] y
);
    external_macro u_macro (
        .a(a),
        .y(y)
    );
endmodule
