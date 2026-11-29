`timescale 1ns/1ps

module master_slave_ff (
    input  wire clk,
    input  wire d,
    output reg  m,
    output reg  q
);
    wire master_en;
    wire slave_en;

`ifdef BUG_REVERSED_PHASE
    // Fault: both phase controls are reversed; sampling moves to falling edge.
    assign master_en = clk;
    assign slave_en  = ~clk;
`else
    // Master follows D while clk is low; slave follows M while clk is high.
    assign master_en = ~clk;
    assign slave_en  = clk;
`endif

    always @(d or master_en) begin
        if (master_en)
            m <= d;
    end

    always @(m or slave_en) begin
        if (slave_en)
            q <= m;
    end
endmodule
