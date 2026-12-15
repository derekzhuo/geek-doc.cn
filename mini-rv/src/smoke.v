// 工具链冒烟模块：组合赋值，验证 iverilog/verilator 链路可用。
// 后续部件（regfile/alu/decoder 等）在各自篇章加入 src/。
`default_nettype none

module mini_rv_smoke (
    input  wire [3:0] a,
    input  wire [3:0] b,
    output wire [4:0] sum
);
    assign sum = a + b;
endmodule

`default_nettype wire
