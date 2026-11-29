`timescale 1ns/1ps

module clock_gates (
    input  wire clk,
    input  wire en,
    output wire gclk_and,
    output wire gclk_latch
);
    reg en_latched;

    initial en_latched = 1'b0;

    // Zero-delay, low-level-transparent behavioral latch.
    always @(clk or en) begin
        if (!clk)
            en_latched = en;
    end

    assign gclk_and   = clk & en;
    assign gclk_latch = clk & en_latched;
endmodule
