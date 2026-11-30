module full_case_base (
    input  wire [1:0] sel,
    output reg        y
);
    always @* begin
        case (sel)
            2'b00: y = 1'b0;
            2'b01: y = 1'b1;
        endcase
    end
endmodule
