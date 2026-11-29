`timescale 1ns/1ps

module d_latch (
    input  wire d,
    input  wire en,
    output reg  q
);
`ifdef BUG_ALWAYS_TRANSPARENT
    // Intentional mutation: q follows d even when en is low.
    always @(d or en) begin
        q <= d;
    end
`else
    always @(d or en) begin
        if (en)
            q <= d;
    end
`endif
endmodule
