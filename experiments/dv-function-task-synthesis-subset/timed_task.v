`timescale 1ns/1ps
module timed_task (
    input  wire       clk,
    input  wire [1:0] a,
    input  wire [1:0] b,
    output reg  [1:0] sum
);
    task automatic add_at_clock;
        output [1:0] value;
        begin
            @(posedge clk);
            value = a + b;
        end
    endtask

    initial begin
        sum = 2'bxx;
        add_at_clock(sum);
    end
endmodule
