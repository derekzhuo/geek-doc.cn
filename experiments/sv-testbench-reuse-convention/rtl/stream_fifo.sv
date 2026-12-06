// stream_fifo.sv —— 参数化流式包 FIFO（valid-ready 握手，深度 4）
// 可综合 RTL：环形指针 + 寄存器阵列，支持 in_last/out_last 包边界与 fill_cnt 状态。
// 与单级 skid 寄存器不同，本模块提供真实的反压缓存，供分层测试平台演练三类用例。
`timescale 1ns/1ps
`default_nettype none

module stream_fifo #(
    parameter int DATA_W = 8,
    parameter int DEPTH  = 4
) (
    input  logic               clk,
    input  logic               rst_n,

    input  logic               in_valid,
    output logic               in_ready,
    input  logic [DATA_W-1:0]  in_data,
    input  logic               in_last,

    output logic               out_valid,
    input  logic               out_ready,
    output logic [DATA_W-1:0]  out_data,
    output logic               out_last,

    output logic [$clog2(DEPTH+1)-1:0] fill_cnt
);

    localparam int ADDR_W = (DEPTH <= 1) ? 1 : $clog2(DEPTH);
    localparam logic [ADDR_W:0] DEPTH_V = DEPTH[ADDR_W:0];

    logic [DATA_W-1:0] mem_data [DEPTH];
    logic              mem_last [DEPTH];
    logic [ADDR_W-1:0] wr_ptr;
    logic [ADDR_W-1:0] rd_ptr;
    logic [ADDR_W:0]   count;

    wire push = in_valid && in_ready;
    wire pop  = out_valid && out_ready;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr <= '0;
            rd_ptr <= '0;
            count  <= '0;
        end else begin
            case ({push, pop})
                2'b10:   count <= count + 1'b1;
                2'b01:   count <= count - 1'b1;
                default: count <= count;
            endcase
            if (push) wr_ptr <= wr_ptr + 1'b1;
            if (pop)  rd_ptr <= rd_ptr + 1'b1;
        end
    end

    always_ff @(posedge clk) begin
        if (push) begin
            mem_data[wr_ptr] <= in_data;
            mem_last[wr_ptr] <= in_last;
        end
    end

    always_comb begin
        in_ready  = (count < DEPTH_V);
        out_valid = (count != '0);
        out_data  = mem_data[rd_ptr];
        out_last  = mem_last[rd_ptr];
        fill_cnt  = count[$bits(fill_cnt)-1:0];
    end

endmodule

`default_nettype wire
