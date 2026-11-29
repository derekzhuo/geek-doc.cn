`timescale 1ns/1ps

module sync_reset_ff (
    input  logic clk,
    input  logic rst_n,
    input  logic d,
    output logic q
);
    always_ff @(posedge clk) begin
        if (!rst_n)
            q <= 1'b0;
        else
            q <= d;
    end
endmodule

module async_reset_ff (
    input  logic clk,
    input  logic rst_n,
    input  logic d,
    output logic q
);
`ifdef MUTATE_ASYNC_SENSITIVITY
    // Fault: the reset event is no longer in the sensitivity list.
    always_ff @(posedge clk) begin
`else
    always_ff @(posedge clk or negedge rst_n) begin
`endif
        if (!rst_n)
            q <= 1'b0;
        else
            q <= d;
    end
endmodule
