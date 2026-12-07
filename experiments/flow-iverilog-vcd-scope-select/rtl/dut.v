// 带 valid/ready 握手、计数器与小状态机的 DUT，内部再嵌一级子模块，
// 让 VCD 层次筛选在 tb、tb.u_dut、tb.u_dut.u_sub 三层之间产生可见差异。
`timescale 1ns/1ps

module sub_reg (
    input  wire clk,
    input  wire rst_n,
    input  wire d,
    output reg  q
);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            q <= 1'b0;
        else
            q <= d;
    end
endmodule

module dut (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       valid,
    input  wire       ready,
    output reg  [7:0] count,
    output reg  [1:0] state,
    output reg  [7:0] regA,
    output reg  [7:0] regB,
    output wire       valid_d
);
    localparam [1:0] S_IDLE = 2'd0;
    localparam [1:0] S_BUSY = 2'd1;
    localparam [1:0] S_DONE = 2'd2;

    sub_reg u_sub (
        .clk(clk), .rst_n(rst_n), .d(valid), .q(valid_d)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count <= 8'd0;
            state <= S_IDLE;
            regA  <= 8'd0;
            regB  <= 8'd0;
        end else if (valid && ready) begin
            count <= count + 8'd1;
            regA  <= regA + 8'd3;
            regB  <= count;
            state <= (state == S_DONE) ? S_IDLE : S_BUSY;
        end else if (valid) begin
            state <= S_BUSY;
        end else begin
            state <= (state == S_BUSY) ? S_DONE : state;
        end
    end
endmodule
