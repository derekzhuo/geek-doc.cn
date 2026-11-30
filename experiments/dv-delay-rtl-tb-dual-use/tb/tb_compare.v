`timescale 1ns/1ps

module tb_compare;
    reg clk;
    reg start;
    wire dut_flag;
    wire stimulus_flag;

`ifdef DUT_DELAY_NETLIST
    delay_line_netlist dut (
`elsif DUT_COUNTER_NETLIST
    counter_flag_netlist dut (
`elsif DUT_COUNTER
    counter_flag dut (
`else
    delay_line dut (
`endif
        .clk  (clk),
        .start(start),
        .flag (dut_flag)
    );

    delay_line stimulus (
        .clk  (clk),
        .start(start),
        .flag (stimulus_flag)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial begin
        start = 1'b0;
        #2 start = 1'b1;
        #8 start = 1'b0;
    end

    integer checks;
    integer passed;
    integer failed;

    task check_point;
        input integer sample;
        input expected;
        begin
            checks = checks + 1;
            if ((dut_flag === expected) && (stimulus_flag === expected)) begin
                passed = passed + 1;
                $display("CHECK sample=%0d time_ns=%0d expected=%b dut=%b stimulus=%b PASS",
                         sample, (sample + 1) * 10, expected, dut_flag, stimulus_flag);
            end else begin
                failed = failed + 1;
                $display("CHECK sample=%0d time_ns=%0d expected=%b dut=%b stimulus=%b FAIL",
                         sample, (sample + 1) * 10, expected, dut_flag, stimulus_flag);
            end
        end
    endtask

    initial begin
        checks = 0;
        passed = 0;
        failed = 0;

        @(negedge clk) check_point(0, 1'b1);
        @(negedge clk) check_point(1, 1'b1);
        @(negedge clk) check_point(2, 1'b0);
        @(negedge clk) check_point(3, 1'b0);

        $display("SUMMARY checks=%0d passed=%0d failed=%0d", checks, passed, failed);
        if (failed != 0)
            $fatal(1, "functional check failed");
        $finish;
    end

    initial begin
        #100;
        $fatal(1, "timeout");
    end
endmodule
