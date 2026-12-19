`default_nettype none

// 反例：时序块使用阻塞赋值，q2 直接看到本沿刚更新的 q1。
module bad_blocking (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [7:0] d,
    output reg  [7:0] q1,
    output reg  [7:0] q2
);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            q1 = 8'h00;
            q2 = 8'h00;
        end else begin
            q1 = d;
            q2 = q1;
        end
    end
endmodule

`default_nettype wire
