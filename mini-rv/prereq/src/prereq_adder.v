`default_nettype none

// 先把两个操作数扩展到 W+1 位再相加，最高位才是进位。
module prereq_adder #(
    parameter W = 4
) (
    input  wire [W-1:0] a,
    input  wire [W-1:0] b,
    output wire [W:0]   sum
);
    assign sum = {1'b0, a} + {1'b0, b};
endmodule

`default_nettype wire
