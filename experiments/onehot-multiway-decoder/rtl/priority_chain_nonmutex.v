`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// priority_chain_nonmutex.v
// 对照模块（故意有缺陷，仅用于实验）：非互斥优先级链造成多热输出。
// 每一级 k 只做「地址是否达到阈值 k」的比较，达到就点亮 sel[k]；
// 没有把「更高优先级级已命中」的抑制信号串进与门，于是相邻级互相重叠：
//   addr = 3 时 sel[0..3] = 4'b1111，addr = 7 时 8 位全亮。
// 正确译码应保证任一拍 sel 最多一位为 1；TB 用 onehot0 检查器抓这个错误。
// 不得用于任何设计，只作阴性对照。
// -----------------------------------------------------------------------------
module priority_chain_nonmutex #(
    parameter N = 3
)(
    input  wire              en,
    input  wire [N-1:0]      addr,
    output reg  [(1<<N)-1:0] sel
);
    localparam OUT_W = (1 << N);
    integer k;

    always @* begin
        sel = {OUT_W{1'b0}};
        if (en)
            for (k = 0; k < OUT_W; k = k + 1)
                if (addr >= k[N-1:0])
                    sel[k] = 1'b1;
    end
endmodule
