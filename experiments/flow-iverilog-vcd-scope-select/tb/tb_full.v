// 档位 full：$dumpvars(0, tb) 从 testbench 根开始递归记录全部层次。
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
        $dumpfile("build/full.vcd");
        $dumpvars(0, tb);
    end

`include "stim.vh"
endmodule
