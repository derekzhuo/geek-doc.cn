module orphan_unused (
    input  wire clk,
    output reg  led
);
    always @(posedge clk)
        led <= ~led;
endmodule
