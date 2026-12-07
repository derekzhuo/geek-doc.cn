// 冲突写对照：RTL 与经过 memory_share 的网表穷举比对（组合读，negedge 采样）
// 重点核对 we_a/we_b 同周期有效时，非阻塞赋值后写生效（B 口赢）的语义是否保持
`timescale 1ns/1ps
module tb_conflict;
    reg clk = 0;
    reg we_a, we_b;
    reg [1:0] addr;
    reg [7:0] d_a, d_b;
    wire [7:0] q_rtl, q_share;

    always #5 clk = ~clk;

    mem_conflict       rtl (.clk(clk), .we_a(we_a), .we_b(we_b), .addr(addr),
                            .d_a(d_a), .d_b(d_b), .q(q_rtl));
    mem_conflict_share shr (.clk(clk), .we_a(we_a), .we_b(we_b), .addr(addr),
                            .d_a(d_a), .d_b(d_b), .q(q_share));

    integer i, mism, prio_check, checked;
    initial begin
        mism = 0; prio_check = 0; checked = 0;
        for (i = 0; i < 4096; i = i + 1) begin
            {we_a, we_b, addr, d_a} = i[11:0];
            d_b = ~d_a;
            @(negedge clk);
            checked = checked + 1;
            if (q_rtl !== q_share) begin
                $display("CYCLE MISMATCH wea=%b web=%b addr=%0d da=%0h db=%0h -> rtl=%0h share=%0h",
                         we_a, we_b, addr, d_a, d_b, q_rtl, q_share);
                mism = mism + 1;
            end
        end

        // 定向用例：同一地址两口同周期写，d_a != d_b，源码顺序上 B 块在后应生效
        for (i = 0; i < 4; i = i + 1) begin
            @(negedge clk);
            we_a = 1; we_b = 1; addr = i[1:0];
            d_a = 8'h11 + i; d_b = 8'h22 + i;
            @(negedge clk);
            if (q_rtl === (8'h22 + i) && q_share === (8'h22 + i))
                prio_check = prio_check + 1;
            else
                $display("PRIORITY FAIL addr=%0d rtl=%0h share=%0h (expect %0h)",
                         i, q_rtl, q_share, 8'h22 + i);
        end

        if (prio_check == 4)
            $display("CONFLICT PRIORITY PASS: both-write cycles, later port B wins in RTL and shared netlist");
        if (mism == 0 && prio_check == 4)
            $display("CONFLICT EXHAUSTIVE PASS: %0d checked cycles identical + 4/4 priority cases", checked);
        else
            $display("CONFLICT FAIL: mism=%0d priority=%0d/4", mism, prio_check);
        $finish;
    end
endmodule
