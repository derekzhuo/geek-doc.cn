// 32-bit combinational ALU, one of the four submodules under top.
module mod_alu #(parameter int W = 32) (
    input  logic [W-1:0] a,
    input  logic [W-1:0] b,
    input  logic [2:0]   op,
    output logic [W-1:0] y,
    output logic         z
);
    always_comb begin
        unique case (op)
            3'd0: y = a + b;
            3'd1: y = a - b;
            3'd2: y = a & b;
            3'd3: y = a | b;
            3'd4: y = a ^ b;
            3'd5: y = a << b[4:0];
            3'd6: y = a >> b[4:0];
            default: y = {W{1'b0}};
        endcase
        z = (y == {W{1'b0}});
    end
endmodule
