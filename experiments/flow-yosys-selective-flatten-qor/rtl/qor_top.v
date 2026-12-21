module qor_top (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       en,
    input  wire [7:0] a,
    input  wire [7:0] b,
    input  wire [7:0] bias,
    input  wire [7:0] offset,
    output wire [9:0] y,
    output wire [9:0] acc_out
);

wire [9:0] result_q;

assign y = result_q + {2'b00, offset};

qor_core u_core (
    .clk(clk),
    .rst_n(rst_n),
    .en(en),
    .a(a),
    .b(b),
    .bias(bias),
    .acc_out(acc_out),
    .result_q(result_q)
);

endmodule
