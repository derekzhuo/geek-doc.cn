module whitebox_demo (
    input  wire [3:0] a,
    input  wire [3:0] b,
    input  wire sel,
    output wire [3:0] y
);
    wire pass_out;

    custom_pass_box u_pass (
        .a(a[0]),
        .b(b[0]),
        .y(pass_out)
    );

    assign y[0] = pass_out;
    assign y[1] = a[1] & b[1];
    assign y[2] = a[2] ^ b[2];
    assign y[3] = sel ? a[3] : b[3];
endmodule
