module lut_demo (
    input  wire [3:0] a,
    input  wire [3:0] b,
    input  wire [1:0] op,
    output reg  [7:0] y
);
    wire [7:0] product = a * b;
    wire [7:0] sum = {4'd0, a} + {4'd0, b};

    always @* begin
        case (op)
            2'd0: y = product;
            2'd1: y = sum;
            2'd2: y = {a ^ b, a & b};
            default: y = {4'd0, a | b};
        endcase
    end
endmodule
