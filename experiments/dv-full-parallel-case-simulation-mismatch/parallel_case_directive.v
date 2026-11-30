module parallel_case_directive (
    input  wire [1:0] req,
    output reg        y
);
    always @* begin
        case (1'b1) // synopsys parallel_case
            req[0]: y = 1'b0;
            req[1]: y = 1'b1;
            default: y = 1'b0;
        endcase
    end
endmodule
