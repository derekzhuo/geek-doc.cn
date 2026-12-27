`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// priority_encoder.v
// 固定优先级编码器（低索引优先）：2^N 位请求向量 → N 位索引 + 独热 grant。
//   - req 全 0：valid = 0，grant 全 0，idx = 0；
//   - req 非 0：grant 只在最低位的 1 处置 1（互斥），idx 为该位索引。
// 与 onehot_decoder 方向相反：这是「2^N 位 → N 位」，靠一条优先级链
// （高索引先写、低索引后写覆盖）实现，用来对比面积与多热敏感性。
// -----------------------------------------------------------------------------
module priority_encoder #(
    parameter N = 3
)(
    input  wire [(1<<N)-1:0] req,
    output reg  [N-1:0]      idx,
    output reg  [(1<<N)-1:0] grant,
    output wire              valid
);
    localparam OUT_W = (1 << N);
    integer i;

    always @* begin
        grant = {OUT_W{1'b0}};
        idx   = {N{1'b0}};
        for (i = OUT_W - 1; i >= 0; i = i - 1) begin
            if (req[i]) begin
                grant = {OUT_W{1'b0}};
                grant[i] = 1'b1;
                idx = i[N-1:0];
            end
        end
    end

    assign valid = |req;
endmodule
