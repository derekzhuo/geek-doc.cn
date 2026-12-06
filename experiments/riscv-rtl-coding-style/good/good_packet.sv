// good_packet.sv —— 合规模块：参数化 valid-ready 单级流水寄存器
// 编码规范要点：
//   1. 文件名与模块名一致，一模块一文件；
//   2. 时钟 clk、低有效复位 rst_n，异步断言、同步释放（释放由 reset_sync 统一同步）；
//   3. 位宽全部参数化，端口显式声明方向与位宽，不依赖隐式网表；
//   4. 时序逻辑 always_ff 只用非阻塞赋值，组合逻辑 always_comb 只用阻塞赋值；
//   5. valid/ready/data 三件套命名，反压期间 valid 与 data 保持稳定。
`timescale 1ns/1ps
`default_nettype none

module good_packet #(
    parameter int DATA_W = 8
) (
    input  logic               clk,
    input  logic               rst_n,
    input  logic               in_valid,
    output logic               in_ready,
    input  logic [DATA_W-1:0]  in_data,
    output logic               out_valid,
    input  logic               out_ready,
    output logic [DATA_W-1:0]  out_data
);

    logic [DATA_W-1:0] data_q;
    logic              valid_q;

    // 时序逻辑：rst_n 下降沿异步清零；正常状态只在时钟沿更新，统一非阻塞赋值。
    // rst_n 的释放由上层 reset_sync 同步到时钟域，避免释放沿亚稳态。
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_q <= 1'b0;
            data_q  <= '0;
        end else if (in_valid && in_ready) begin
            valid_q <= 1'b1;
            data_q  <= in_data;
        end else if (out_valid && out_ready) begin
            valid_q <= 1'b0;
        end
    end

    // 组合逻辑：本寄存器为空、或下游本拍能取走时，可以接收新数据
    always_comb begin
        in_ready = !valid_q || out_ready;
    end

    assign out_valid = valid_q;
    assign out_data  = data_q;

endmodule

`default_nettype wire
