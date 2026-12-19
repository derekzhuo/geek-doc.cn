`default_nettype none

// 两个非阻塞赋值在同一个沿采样旧值：q2 得到更新前的 q1。
module prereq_pair (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [7:0] d,
    output reg  [7:0] q1,
    output reg  [7:0] q2
);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            q1 <= 8'h00;
            q2 <= 8'h00;
        end else begin
            q1 <= d;
            q2 <= q1;
        end
    end
endmodule

`default_nettype wire
