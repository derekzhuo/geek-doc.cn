module top (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        en,
    input  wire [15:0] d_in,
    output wire [15:0] q4,
    output wire [15:0] q8,
    output wire [15:0] q16
);
    delay_reg #(.WIDTH(4))  u4  (
        .clk(clk), .rst_n(rst_n), .en(en),
        .d(d_in[3:0]),  .q(q4[3:0])
    );
    assign q4[15:4] = 12'b0;

    delay_reg #(.WIDTH(8))  u8  (
        .clk(clk), .rst_n(rst_n), .en(en),
        .d(d_in[7:0]),  .q(q8[7:0])
    );
    assign q8[15:8] = 8'b0;

    delay_reg #(.WIDTH(16)) u16 (
        .clk(clk), .rst_n(rst_n), .en(en),
        .d(d_in[15:0]), .q(q16[15:0])
    );
endmodule
