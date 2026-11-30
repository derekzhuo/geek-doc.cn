module parallel_case_fixed (
    input  wire [1:0] req,
    output reg        y
);
    always @* begin
        y = 1'b0;
        if (req[0] == 1'b1)
            y = 1'b0;
        else if (req[1] == 1'b1)
            y = 1'b1;
    end
endmodule
