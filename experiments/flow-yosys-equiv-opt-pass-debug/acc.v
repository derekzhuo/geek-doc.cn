// 带使能与同步复位的 8 位累加器：equiv_opt 实验的含寄存器小设计
module acc #(
    parameter integer WIDTH = 8
) (
    input  wire             clk,
    input  wire             rst_n,
    input  wire             en,
    input  wire [WIDTH-1:0] din,
    output reg  [WIDTH-1:0] sum
);
    always @(posedge clk) begin
        if (!rst_n)
            sum <= {WIDTH{1'b0}};
        else if (en)
            sum <= sum + din;
    end
endmodule
