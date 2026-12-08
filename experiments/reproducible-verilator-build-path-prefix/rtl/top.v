// Tiny synchronous design used only to give Verilator a real Verilog source
// whose absolute path can end up baked into the generated C++ model and ELF.
module top (
    input  wire       clk,
    input  wire [7:0] a,
    output reg  [8:0] s
);
    always @(posedge clk) begin
        s <= a + 8'd1;
    end
endmodule
