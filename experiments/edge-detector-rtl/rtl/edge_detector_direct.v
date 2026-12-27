// 阴性对照：不经过同步，直接用本拍输入与上一拍寄存器比较。
// 异步输入在时钟沿之间的毛刺会让 direct_rise / direct_fall 组合输出瞬时误脉冲。
`timescale 1ns/1ps
module edge_detector_direct (
    input  wire clk,
    input  wire rst_n,
    input  wire async_in,
    output wire prev_async,
    output wire direct_rise,
    output wire direct_fall
);
    reg prev_q;

    always @(posedge clk) begin
        if (!rst_n)
            prev_q <= 1'b0;
        else
            prev_q <= async_in;
    end

    assign prev_async  = prev_q;
    assign direct_rise =  async_in & ~prev_q;
    assign direct_fall = ~async_in &  prev_q;
endmodule
