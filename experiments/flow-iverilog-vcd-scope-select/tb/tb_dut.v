// 档位 dut：$dumpvars(0, tb.u_dut) 只记录 DUT 子树，
// testbench 层的 clk、rst_n、valid、ready 等激励信号不进 VCD。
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
        $dumpfile("build/dut.vcd");
        $dumpvars(0, tb.u_dut);
    end

`include "stim.vh"
endmodule
