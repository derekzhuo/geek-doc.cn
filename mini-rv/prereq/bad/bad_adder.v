`default_nettype none

// 反例：加法先在 4 位临时变量中截断，再扩展到 5 位，进位已经丢失。
module bad_adder (
    input  wire [3:0] a,
    input  wire [3:0] b,
    output wire [4:0] sum
);
    wire [3:0] narrow_sum;

    assign narrow_sum = a + b;
    assign sum = {1'b0, narrow_sum};
endmodule

`default_nettype wire
