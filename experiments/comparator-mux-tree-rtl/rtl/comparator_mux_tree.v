`timescale 1ns/1ps
// 比较器与多路选择器树：可综合 RTL 基线（Verilog-2001，iverilog/Verilator 同源）
// 位宽由 WIDTH 参数决定，默认 8 位，便于穷举全部 65536 组输入对。
module comparator_mux_tree #(
    parameter WIDTH = 8
)(
    input  wire [WIDTH-1:0] a,
    input  wire [WIDTH-1:0] b,
    output wire             ult,   // unsigned a < b
    output wire             ugt,   // unsigned a > b
    output wire             slt,   // signed a < b
    output wire             sgt,   // signed a > b
    input  wire [3:0]       req,   // 4 路独热请求，req[0] 优先级最高
    input  wire [1:0]       sel,   // 2 位二进制选择下标，驱动平衡 mux 树
    input  wire [WIDTH-1:0] d0,
    input  wire [WIDTH-1:0] d1,
    input  wire [WIDTH-1:0] d2,
    input  wire [WIDTH-1:0] d3,
    output wire [WIDTH-1:0] grant_pri,  // 固定优先级选择结果
    output wire [WIDTH-1:0] data_bal    // 平衡 mux 树选择结果
);

    // 无符号比较：位模式直接按无符号数解释
    assign ult = (a < b);
    assign ugt = (a > b);

    // 有符号比较：$signed 只改变解释方式，不改变位模式
    assign slt = ($signed(a) < $signed(b));
    assign sgt = ($signed(a) > $signed(b));

    // 固定优先级链：req[0] 最高，串行穿过 3 级 2:1 mux；无请求时输出 0
    assign grant_pri = req[0] ? d0 :
                       req[1] ? d1 :
                       req[2] ? d2 :
                       req[3] ? d3 : {WIDTH{1'b0}};

    // 平衡 mux 树：第一层按 sel[0] 两两选，第二层按 sel[1] 选，路径仅 2 级
    wire [WIDTH-1:0] pair_lo = sel[0] ? d1 : d0;
    wire [WIDTH-1:0] pair_hi = sel[0] ? d3 : d2;
    assign data_bal = sel[1] ? pair_hi : pair_lo;

endmodule
