module qor_arith #(
    parameter WIDTH = 8
) (
    input  wire                  clk,
    input  wire                  rst_n,
    input  wire                  en,
    input  wire [WIDTH-1:0]      a,
    input  wire [WIDTH-1:0]      b,
    output wire [WIDTH+1:0]      scaled,
    output reg  [WIDTH+1:0]      acc_q
);

wire [WIDTH:0] arith_sum;

assign arith_sum = {1'b0, a} + {1'b0, b};
assign scaled = {1'b0, arith_sum} + {2'b00, a};

always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        acc_q <= {(WIDTH+2){1'b0}};
    else if (en)
        acc_q <= acc_q + scaled;
end

endmodule
