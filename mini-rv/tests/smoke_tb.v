`timescale 1ns/1ps
`default_nettype none

module smoke_tb;
    reg  [3:0] a;
    reg  [3:0] b;
    wire [4:0] sum;

    mini_rv_smoke dut (.a(a), .b(b), .sum(sum));

    integer errors = 0;

    initial begin
        a = 4'd3;  b = 4'd5;  #10;
        if (sum !== 5'd8) begin
            $display("FAIL: 3+5 expected 8 got %0d", sum);
            errors = errors + 1;
        end

        a = 4'd15; b = 4'd15; #10;
        if (sum !== 5'd30) begin
            $display("FAIL: 15+15 expected 30 got %0d", sum);
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("smoke_tb: ALL TESTS PASSED");
            $finish(0);
        end else begin
            $display("smoke_tb: %0d FAILURE(S)", errors);
            $finish(1);
        end
    end
endmodule

`default_nettype wire
