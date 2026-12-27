`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// onehot_decoder.v
// 参数化独热（one-hot）输出多路译码器：N 位地址 → 2^N 位选择线。
//   - en = 0            ：sel 全 0（关闭，miss = 0）
//   - en = 1 且已映射   ：sel 恰好一位为 1（1 << addr），hit = 1
//   - en = 1 且未映射   ：sel 全 0（默认分支，合法），miss = 1
// MAPPED 掩码的每一位对应一条输出线：置 1 表示该地址已映射。
// CHECK_EN = 1（默认）：例化 onehot0_check 对输出做「全 0 或恰好一位为 1」的
//   后置检查；CHECK_EN = 0 仅供综合面积对照（此时 onehot0 恒为 1，不具检查意义）。
// -----------------------------------------------------------------------------
module onehot_decoder #(
    parameter N = 3,
    parameter [((1<<N)-1):0] MAPPED = {((1<<N)){1'b1}},
    parameter CHECK_EN = 1
)(
    input  wire              en,
    input  wire [N-1:0]      addr,
    output reg  [(1<<N)-1:0] sel,
    output wire              hit,
    output wire              miss,
    output wire              onehot0
);
    localparam OUT_W = (1 << N);
    localparam [OUT_W-1:0] ONE = {{(OUT_W-1){1'b0}}, 1'b1};

    always @* begin
        if (en)
            sel = MAPPED & (ONE << addr);
        else
            sel = {OUT_W{1'b0}};
    end

    assign hit  = |sel;
    assign miss = en & ~(|sel);

    generate
        if (CHECK_EN) begin : g_check
            onehot0_check #(.W(OUT_W)) u_onehot0_check (
                .vec     (sel),
                .onehot0 (onehot0)
            );
        end else begin : g_no_check
            assign onehot0 = 1'b1;
        end
    endgenerate
endmodule
