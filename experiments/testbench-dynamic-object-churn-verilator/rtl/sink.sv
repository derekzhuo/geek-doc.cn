// 一级流水 sink：输入事务在下一拍原样吐出，刻意保持最小逻辑，
// 让三种 driver 策略的差异集中在 testbench 对象生命周期，而不是 RTL 运算。
module sink #(
    parameter int ID_W   = 32,
    parameter int ADDR_W = 32,
    parameter int LEN_W  = 16
) (
    input  logic              clk,
    input  logic              rst_n,
    input  logic              in_valid,
    input  logic [ID_W-1:0]   in_id,
    input  logic [ADDR_W-1:0] in_addr,
    input  logic [LEN_W-1:0]  in_len,
    input  logic              in_op,
    output logic              out_valid,
    output logic [ID_W-1:0]   out_id,
    output logic [ADDR_W-1:0] out_addr,
    output logic [LEN_W-1:0]  out_len,
    output logic              out_op
);
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            out_valid <= 1'b0;
            out_id    <= '0;
            out_addr  <= '0;
            out_len   <= '0;
            out_op    <= 1'b0;
        end else begin
            out_valid <= in_valid;
            out_id    <= in_id;
            out_addr  <= in_addr;
            out_len   <= in_len;
            out_op    <= in_op;
        end
    end
endmodule
