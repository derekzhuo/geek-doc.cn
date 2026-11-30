`timescale 1ns/1ps

module tb_pipe3;
    logic       clk;
    logic       rst_n;
    logic [7:0] din;
    wire  [7:0] s1;
    wire  [7:0] s2;
    wire  [7:0] s3;

    logic [7:0]  stimulus [0:5];
    logic [23:0] expected [0:5];
    integer checks;
    integer failures;
    integer cycle;
    logic check_active;

    pipe3 dut (
        .clk   (clk),
        .rst_n (rst_n),
        .din   (din),
        .s1    (s1),
        .s2    (s2),
        .s3    (s3)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic check_one(
        input logic [7:0] actual,
        input logic [7:0] expected_value,
        input integer stage
    );
        begin
            checks = checks + 1;
            if (actual !== expected_value) begin
                failures = failures + 1;
                $display("CHECK_FAIL cycle=%0d stage=s%0d actual=%02x expected=%02x time=%0d",
                         cycle, stage, actual, expected_value, $time);
            end
        end
    endtask

    task automatic check_outputs(input integer index);
        begin
            check_one(s1, expected[index-1][23:16], 1);
            check_one(s2, expected[index-1][15:8], 2);
            check_one(s3, expected[index-1][7:0], 3);
        end
    endtask

    initial begin
        $readmemh("vectors/stimulus.mem", stimulus);
        $readmemh("vectors/expected.mem", expected);
        checks = 0;
        failures = 0;
        check_active = $test$plusargs("CHECK_ACTIVE");
        rst_n = 1'b0;
        din = stimulus[0];

        // One reset edge at 5 ns; functional cycles start at 15 ns.
        @(negedge clk);
        rst_n = 1'b1;

        for (cycle = 1; cycle <= 6; cycle = cycle + 1) begin
            @(posedge clk);
            if (check_active) begin
                check_outputs(cycle);
            end else begin
                #1ps;
                check_outputs(cycle);
            end

            @(negedge clk);
            if (cycle < 6)
                din = stimulus[cycle];
        end

        if (failures == 0) begin
            if (check_active)
                $display("SCOREBOARD_PASS checks=%0d failures=0 sample=active", checks);
            else
                $display("SCOREBOARD_PASS checks=%0d failures=0 sample=after_nba", checks);
            $finish;
        end else begin
            if (check_active)
                $display("SCOREBOARD_FAIL checks=%0d failures=%0d sample=active", checks, failures);
            else
                $display("SCOREBOARD_FAIL checks=%0d failures=%0d sample=after_nba", checks, failures);
            $fatal(1, "scoreboard sampling-point self-check failed");
        end
    end
endmodule
