`timescale 1ns/1ps
module tb_hdl_compare;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg d = 1'b0;
    reg driver = 1'b0;
    wire q_before;
    wire q_after;
    wire q_reset;
    wire w_before;
    wire w_after;
    wire w_reset;

    force_demo u_before (
        .clk(clk), .rst_n(rst_n), .d(d), .driver(driver),
        .q(q_before), .w(w_before)
    );
    force_demo u_after (
        .clk(clk), .rst_n(rst_n), .d(d), .driver(driver),
        .q(q_after), .w(w_after)
    );
    force_demo u_reset (
        .clk(clk), .rst_n(rst_n), .d(d), .driver(driver),
        .q(q_reset), .w(w_reset)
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
    end

    initial begin
        #30 force u_before.q = 1'b1;
        #3;
        $display("EF011_HDL_COMPARE before_release time_ps=%0t q=%b", $time, q_before);
        release u_before.q;
        $display("EF011_HDL_COMPARE before_release_immediate time_ps=%0t q=%b", $time, q_before);
        #0.001;
        $display("EF011_HDL_COMPARE before_release_settled time_ps=%0t q=%b", $time, q_before);
        #2;
        $display("EF011_HDL_COMPARE before_next_posedge time_ps=%0t q=%b", $time, q_before);
    end

    initial begin
        #30 force u_after.q = 1'b1;
        #5.001;
        $display("EF011_HDL_COMPARE after_forced_posedge time_ps=%0t q=%b", $time, q_after);
        #5;
        release u_after.q;
        $display("EF011_HDL_COMPARE after_release_immediate time_ps=%0t q=%b", $time, q_after);
        #0.001;
        $display("EF011_HDL_COMPARE after_release_settled time_ps=%0t q=%b", $time, q_after);
        #5;
        $display("EF011_HDL_COMPARE after_next_posedge time_ps=%0t q=%b", $time, q_after);
    end

    initial begin
        #50 force u_reset.q = 1'b1;
        #7.001;
        $display("EF011_HDL_COMPARE reset_forced time_ps=%0t rst_n=%b q=%b", $time, rst_n, q_reset);
        release u_reset.q;
        $display("EF011_HDL_COMPARE reset_release_immediate time_ps=%0t rst_n=%b q=%b", $time, rst_n, q_reset);
        #0.001;
        $display("EF011_HDL_COMPARE reset_release_settled time_ps=%0t rst_n=%b q=%b", $time, rst_n, q_reset);
        #8;
        $display("EF011_HDL_COMPARE reset_next_posedge time_ps=%0t rst_n=%b q=%b", $time, rst_n, q_reset);
    end

    initial begin
        #90 $finish;
    end
endmodule
