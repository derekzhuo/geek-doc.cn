// 边沿检测模块：两级同步 + 一拍历史寄存 → 单拍上升/下降沿脉冲
// SYNC_STAGES 至少为 2；默认 2 级同步器。
`timescale 1ns/1ps
module edge_detector #(
    parameter SYNC_STAGES = 2
)(
    input  wire             clk,
    input  wire             rst_n,
    input  wire             async_in,
    output wire             sync_level,
    output wire             rise_pulse,
    output wire             fall_pulse
);
    reg [SYNC_STAGES-1:0] sync_q;
    reg                   prev_q;

    always @(posedge clk) begin
        if (!rst_n) begin
            sync_q <= {SYNC_STAGES{1'b0}};
            prev_q <= 1'b0;
        end else begin
            sync_q <= {sync_q[SYNC_STAGES-2:0], async_in};
            prev_q <= sync_q[SYNC_STAGES-1];
        end
    end

    assign sync_level = sync_q[SYNC_STAGES-1];
    assign rise_pulse =  sync_level & ~prev_q;
    assign fall_pulse = ~sync_level &  prev_q;
endmodule
