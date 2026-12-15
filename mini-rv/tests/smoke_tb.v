`timescale 1ns/1ps
`default_nettype none

module smoke_tb;
    reg  [3:0] a;
    reg  [3:0] b;
    wire [4:0] sum;

    mini_rv_smoke dut (.a(a), .b(b), .sum(sum));

    integer errors = 0;

    task check_sum;
        input [3:0] av;
        input [3:0] bv;
        input [4:0] expected;
        begin
            a = av;
            b = bv;
            #10;
            if (sum !== expected) begin
                $display("FAIL: %0d + %0d expected %0d got %0d",
                         av, bv, expected, sum);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        check_sum(4'd3, 4'd5, 5'd8);
        check_sum(4'd15, 4'd15, 5'd30);

        if (errors == 0) begin
            $display("smoke_tb: ALL TESTS PASSED");
            $finish(0);
        end else begin
            $display("smoke_tb: %0d FAILURE(S)", errors);
            $fatal(1, "smoke test failed");
        end
    end
endmodule

`default_nettype wire
