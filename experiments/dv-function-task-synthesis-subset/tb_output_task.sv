`timescale 1ns/1ps
module tb_output_task;
    reg  [1:0] a;
    reg  [1:0] b;
    wire [1:0] sum;
    integer vector;
    integer errors;
    reg [1:0] expected;

    output_task dut (.a(a), .b(b), .sum(sum));
    `include "reference_sum.vh"

    initial begin
        errors = 0;
        for (vector = 0; vector < 16; vector = vector + 1) begin
            {a, b} = vector[3:0];
            expected = reference_sum(vector[3:0]);
            #1;
            if (sum !== expected) begin
                errors = errors + 1;
                $display("OUTPUT_TASK_MISMATCH vector=%0d a=%0d b=%0d actual=%0d expected=%0d", vector, a, b, sum, expected);
            end else begin
                $display("OUTPUT_TASK_MATCH vector=%0d a=%0d b=%0d sum=%0d", vector, a, b, sum);
            end
        end
        if (errors != 0)
            $fatal(1, "OUTPUT_TASK_FAIL vectors=16 errors=%0d", errors);
        $display("OUTPUT_TASK_PASS vectors=16 errors=0");
        $finish;
    end
endmodule
