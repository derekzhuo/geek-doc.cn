// 纯 RTL 仿真探针：同一块 RAM 被两个 always 块非阻塞写时，iverilog 到底让谁生效
// 第一段：4096 穷举周期，统计 we_a=we_b=1 的双写周期里 A 口/B 口各生效多少次
// 第二段：固定同地址连续 8 拍双写，逐拍打印生效方，观察是否存在稳定优先级
`timescale 1ns/1ps
module tb_winner;
    reg clk = 0;
    always #5 clk = ~clk;
    reg we_a, we_b;
    reg [1:0] addr;
    reg [7:0] d_a, d_b;
    wire [7:0] q;

    mem_conflict dut (.clk(clk), .we_a(we_a), .we_b(we_b), .addr(addr),
                      .d_a(d_a), .d_b(d_b), .q(q));

    integer i, a_win, b_win, dual, k;
    initial begin
        a_win = 0; b_win = 0; dual = 0;

        // 第一段：全组合穷举
        for (i = 0; i < 4096; i = i + 1) begin
            {we_a, we_b, addr, d_a} = i[11:0];
            d_b = ~d_a;
            @(negedge clk);
            if (we_a && we_b) begin
                dual = dual + 1;
                if (q === d_a) a_win = a_win + 1;
                else if (q === d_b) b_win = b_win + 1;
            end
        end
        $display("EXHAUST dual-write cycles=%0d  iverilog A-wins=%0d  B-wins=%0d",
                 dual, a_win, b_win);

        // 第二段：同地址连续双写，逐拍生效方
        addr = 0; we_a = 1; we_b = 1;
        for (k = 0; k < 8; k = k + 1) begin
            d_a = 8'h10 + k;
            d_b = 8'hA0 + k;
            @(negedge clk);
            $display("SEQ cycle=%0d da=%0h db=%0h q=%0h winner=%s",
                     k, d_a, d_b, q, q === d_a ? "A" : (q === d_b ? "B" : "?"));
        end
        $finish;
    end
endmodule
