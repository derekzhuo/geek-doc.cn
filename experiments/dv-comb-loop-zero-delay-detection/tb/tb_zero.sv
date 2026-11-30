`timescale 1ns/1ps
module tb_zero;
    wire y;

    loop_zero dut (.y(y));

    initial begin
        force dut.a = 1'b0;
        force dut.b = 1'b1;
        force dut.c = 1'b0;
        #1;
        release dut.a;
        release dut.b;
        release dut.c;
        #9;
        $display("ZERO_REACHED time=%0t a=%b b=%b c=%b", $time, dut.a, dut.b, dut.c);
        $finish;
    end
endmodule
