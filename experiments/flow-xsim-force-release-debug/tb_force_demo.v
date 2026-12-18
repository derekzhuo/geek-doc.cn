`timescale 1ns/1ps
module tb_force_demo;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg d = 1'b0;
    reg driver = 1'b0;
    wire q;
    wire w;

    force_demo dut (
        .clk(clk),
        .rst_n(rst_n),
        .d(d),
        .driver(driver),
        .q(q),
        .w(w)
    );

    always #5 clk = ~clk;

    initial begin
        #12 rst_n = 1'b1;
        #45 rst_n = 1'b0;
        #10 rst_n = 1'b1;
    end

    initial begin
        #13 d = 1'b1;
        #10 d = 1'b0;
        #40 d = 1'b1;
        #20 d = 1'b0;
        #20 $finish;
    end

    initial begin
        #31 driver = 1'b1;
        #2  driver = 1'b0;
        #8  driver = 1'b1;
        #2  driver = 1'b0;
    end

    initial begin
        $monitor("EF011_HDL time_ps=%0t rst_n=%b d=%b driver=%b q=%b w=%b",
                 $time, rst_n, d, driver, q, w);
    end
endmodule
