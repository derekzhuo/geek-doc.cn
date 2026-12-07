// 三向穷举对照：RTL、未经 memory_share 的网表、经过 memory_share 的网表
// 组合读路径，在 negedge（写 NBA 已落、组合读稳定）采样比对
// 覆盖 sel(2) x we(2) x addr(4) x d_a(256)，两趟交换数据角色
`timescale 1ns/1ps
module tb_excl;
    reg clk = 0;
    reg sel, we;
    reg [1:0] addr;
    reg [7:0] d_a, d_b;
    wire [7:0] q_rtl, q_noshare, q_share;

    always #5 clk = ~clk;

    mem_excl         rtl (.clk(clk), .sel(sel), .we(we), .addr(addr),
                          .d_a(d_a), .d_b(d_b), .q(q_rtl));
    mem_excl_noshare nsh (.clk(clk), .sel(sel), .we(we), .addr(addr),
                          .d_a(d_a), .d_b(d_b), .q(q_noshare));
    mem_excl_share   shr (.clk(clk), .sel(sel), .we(we), .addr(addr),
                          .d_a(d_a), .d_b(d_b), .q(q_share));

    integer i, j, mism, checked;
    reg [7:0] da;
    initial begin
        mism = 0; checked = 0;
        for (j = 0; j < 2; j = j + 1) begin
            for (i = 0; i < 4096; i = i + 1) begin
                {sel, we, addr, da} = i[11:0];
                d_a = (j == 0) ? da : ~da;
                d_b = (j == 0) ? ~da : da;
                @(negedge clk);
                checked = checked + 1;
                if (q_rtl !== q_noshare || q_rtl !== q_share) begin
                    $display("CYCLE MISMATCH sel=%b we=%b addr=%0d da=%0h db=%0h -> rtl=%0h noshare=%0h share=%0h",
                             sel, we, addr, d_a, d_b, q_rtl, q_noshare, q_share);
                    mism = mism + 1;
                end
            end
        end

        // 写后读回：四个地址分别走 A 口、B 口写特征值，组合读立即反映
        for (i = 0; i < 4; i = i + 1) begin
            @(negedge clk);
            sel = 0; we = 1; addr = i[1:0]; d_a = 8'hA0 + i; d_b = 8'h00;
            @(negedge clk);
            if (q_rtl !== (8'hA0 + i) || q_noshare !== (8'hA0 + i) ||
                q_share !== (8'hA0 + i)) begin
                $display("READBACK A FAIL addr=%0d rtl=%0h noshare=%0h share=%0h",
                         i, q_rtl, q_noshare, q_share);
                mism = mism + 1;
            end
            sel = 1; we = 1; addr = i[1:0]; d_a = 8'h00; d_b = 8'hB0 + i;
            @(negedge clk);
            if (q_rtl !== (8'hB0 + i) || q_noshare !== (8'hB0 + i) ||
                q_share !== (8'hB0 + i)) begin
                $display("READBACK B FAIL addr=%0d rtl=%0h noshare=%0h share=%0h",
                         i, q_rtl, q_noshare, q_share);
                mism = mism + 1;
            end
        end

        if (mism == 0)
            $display("EXCL EXHAUSTIVE PASS: %0d checked cycles + 8 readback points, 3-way identical", checked);
        else
            $display("EXCL EXHAUSTIVE FAIL: %0d mismatches", mism);
        $finish;
    end
endmodule
