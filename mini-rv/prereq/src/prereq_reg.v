`default_nettype none

// 低有效异步复位；未使能时不赋值，触发器自然保持。
module prereq_reg (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       en,
    input  wire [7:0] d,
    output reg  [7:0] q
);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            q <= 8'h00;
        else if (en)
            q <= d;
    end
endmodule

`default_nettype wire
