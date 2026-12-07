// 档位 single：$dumpvars(1, tb.u_dut.regA) 只记录单个寄存器信号，
// 深度参数 1 对信号参数而言就是该信号本身，不展开同层其它信号。
`timescale 1ns/1ps
module tb;
    reg clk, rst_n, valid, ready;
    wire [7:0] count, regA, regB;
    wire [1:0] state;
    wire valid_d;
    integer i;

    dut u_dut (
        .clk(clk), .rst_n(rst_n), .valid(valid), .ready(ready),
        .count(count), .state(state), .regA(regA), .regB(regB),
        .valid_d(valid_d)
    );

    initial begin
        $dumpfile("build/single.vcd");
        $dumpvars(1, tb.u_dut.regA);
    end

`include "stim.vh"
endmodule
