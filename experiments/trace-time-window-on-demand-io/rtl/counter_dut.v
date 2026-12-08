`timescale 1ns/1ps

// Deterministic counter DUT. When inject_fault pulses, the counter skips
// one count so the testbench's expected value diverges at that cycle.
module counter_dut (
    input wire clk,
    input wire rst_n,
    input wire enable,
    input wire inject_fault,
    output reg [15:0] count,
    output reg err_flag
);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count <= 16'd0;
            err_flag <= 1'b0;
        end else if (enable) begin
            err_flag <= inject_fault;
            if (inject_fault)
                count <= count + 16'd2;
            else
                count <= count + 16'd1;
        end
    end
endmodule
