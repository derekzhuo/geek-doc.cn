// 最小可综合模块：带时钟使能与同步复位的参数化加法计数器。
// 作为工具链冒烟载体，验证 iverilog 仿真、Verilator lint 与 Yosys 综合链路。
module counter #(
    parameter integer WIDTH = 8
) (
    input  wire             clk,
    input  wire             rst_n,   // 低有效同步复位
    input  wire             en,      // 时钟使能
    output reg  [WIDTH-1:0] count
);
    always @(posedge clk) begin
        if (!rst_n)
            count <= {WIDTH{1'b0}};
        else if (en)
            count <= count + 1'b1;
    end
endmodule
