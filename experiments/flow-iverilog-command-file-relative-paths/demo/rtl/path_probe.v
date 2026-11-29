`timescale 1ns/1ps

module path_probe (
    input  wire [7:0] din,
    output wire [7:0] dout
);
    assign dout = din ^ 8'h5a;
endmodule
