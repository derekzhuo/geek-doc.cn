(* blackbox *)
module external_macro (
    input  wire [1:0] a,
    output wire [1:0] y
);
endmodule

module blackbox_demo (
    input  wire [3:0] a,
    input  wire [3:0] b,
    output wire [3:0] y,
    output wire [1:0] macro_y
);
    assign y = (a & b) ^ {a[1:0], b[1:0]};

    external_macro u_macro (
        .a(a[1:0]),
        .y(macro_y)
    );
endmodule
