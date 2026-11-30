module comb_function (
    input  wire [1:0] a,
    input  wire [1:0] b,
    output reg  [1:0] sum
);
    function [1:0] add_mod4;
        input [1:0] lhs;
        input [1:0] rhs;
        begin
            add_mod4 = lhs + rhs;
        end
    endfunction

    always @* begin
        sum = add_mod4(a, b);
    end
endmodule
