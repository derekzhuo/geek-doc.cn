// 演示 Verilator 源码级 coverage_off/on 元注释的唯一模块级裁剪手段。
// 第一个 always 块包在 off/on 之间，第二个 always 块留在区外：
// 保留注释的构建只统计块外逻辑，剥掉注释的构建两个块都统计。
module cov_off_demo (
    input       clk,
    input       rst_n,
    input       en,
    input [7:0] d,
    output reg [7:0] q,
    output reg [7:0] q2
);
/* verilator coverage_off */
always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        q <= 8'd0;
    else if (en)
        q <= d;
end
/* verilator coverage_on */

always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        q2 <= 8'd0;
    else
        q2 <= q + d;
end
endmodule
