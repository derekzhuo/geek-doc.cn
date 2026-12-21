module qor_core (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       en,
    input  wire [7:0] a,
    input  wire [7:0] b,
    input  wire [7:0] bias,
    output wire [9:0] acc_out,
    output reg  [9:0] result_q
);

wire [9:0] scaled;
wire [9:0] acc_q;
wire [9:0] adjusted;

assign adjusted = scaled + {2'b00, bias};
assign acc_out = acc_q;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        result_q <= 10'd0;
    else if (en)
        result_q <= adjusted;
end

qor_arith #(
    .WIDTH(8)
) u_arith (
    .clk(clk),
    .rst_n(rst_n),
    .en(en),
    .a(a),
    .b(b),
    .scaled(scaled),
    .acc_q(acc_q)
);

endmodule
