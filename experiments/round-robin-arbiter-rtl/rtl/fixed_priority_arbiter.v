`timescale 1ns/1ps
// 固定优先级仲裁器（N 主，编号越小优先级越高）
// 契约：
//   1) 空闲时同拍组合选人：grant 在请求出现当拍给出，选编号最小的请求者；
//   2) grant 互斥且只发给请求者：grant 至多一位为 1，且 grant 是 req 的子集；
//   3) grant 保持：已授权者只要 req 仍为 1，grant 就一直归它，更高优先级插队不抢占；
//      已授权者撤掉 req 后，同一拍组合重选下一个最高优先级请求者（无缝交接）。
module fixed_priority_arbiter #(
    parameter N = 4
)(
    input  wire         clk,
    input  wire         rst_n,
    input  wire [N-1:0] req,
    output reg  [N-1:0] grant,
    output reg  [N-1:0] owner,
    output reg          locked
);
    reg [N-1:0] pick;
    reg [N-1:0] hold_ok;
    reg         higher;
    integer     i;

    // 优先级链：higher 记录「比当前位编号更小（优先级更高）的请求里是否已有 1」。
    // 一旦高优先级位命中，后面的位都被 ~higher 屏蔽，输出天然独热。
    always @* begin
        pick   = {N{1'b0}};
        higher = 1'b0;
        for (i = 0; i < N; i = i + 1) begin
            pick[i] = req[i] & ~higher;
            higher  = higher | req[i];
        end
    end

    // grant 选择：已锁定且 owner 仍在请求 -> 保持 owner；否则按优先级链重选。
    always @* begin
        hold_ok = (locked && (|(req & owner))) ? owner : {N{1'b0}};
        if (|hold_ok)
            grant = owner;
        else
            grant = pick;
    end

    // 锁存当前赢家：只要它下一拍还在请求，grant 就保持归它。
    always @(posedge clk) begin
        if (!rst_n) begin
            locked <= 1'b0;
            owner  <= {N{1'b0}};
        end else begin
            locked <= |grant;
            owner  <= grant;
        end
    end
endmodule
