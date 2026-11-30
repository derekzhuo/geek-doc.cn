`timescale 1ns/1ps
module tb_timed_task;
    reg        clk;
    reg  [1:0] a;
    reg  [1:0] b;
    wire [1:0] sum;

    timed_task dut (.clk(clk), .a(a), .b(b), .sum(sum));

    initial begin
        clk = 1'b0;
        a = 2'd1;
        b = 2'd2;
        #1;
        if (sum !== 2'bxx)
            $fatal(1, "TIMED_TASK_EARLY time=%0t sum=%b", $time, sum);
        $display("TIMED_TASK_BEFORE time=%0t sum=%b", $time, sum);
        #4 clk = 1'b1;
        #1;
        if (sum !== 2'd3)
            $fatal(1, "TIMED_TASK_WRONG time=%0t sum=%b", $time, sum);
        $display("TIMED_TASK_AFTER time=%0t sum=%0d", $time, sum);
        $display("TIMED_TASK_PASS wait=posedge_clk result=3");
        $finish;
    end
endmodule
