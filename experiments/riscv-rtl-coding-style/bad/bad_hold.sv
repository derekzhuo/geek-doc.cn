// bad_hold.sv —— 违例组的辅助模块，参数化位宽保持寄存器。
// 模块本身写法中性，问题出在 bad_packet 的实例化连接：4 位信号接到 8 位端口。
`timescale 1ns/1ps
`default_nettype none

module bad_hold #(
    parameter int W = 8
) (
    input  logic [W-1:0] d,
    output logic [W-1:0] q
);

    assign q = d;

endmodule

`default_nettype wire
