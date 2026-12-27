`timescale 1ns/1ps
module tb_free_running_timer;
    reg        clk = 0;
    reg        rst_n = 0;
    reg        preset = 0;
    reg [63:0] preset_val = 64'h0;
    reg        read_lo = 0;
    reg [31:0] cmp_lo = 32'h0;
    reg [31:0] cmp_hi = 32'h0;
    wire [31:0] cnt_lo, cnt_hi;
    wire [63:0] cnt;
    wire        match;

    free_running_timer #(.WIDTH(64)) dut (
        .clk(clk), .rst_n(rst_n), .preset(preset), .preset_val(preset_val),
        .read_lo(read_lo), .cmp_lo(cmp_lo), .cmp_hi(cmp_hi),
        .cnt_lo(cnt_lo), .cnt_hi(cnt_hi), .cnt(cnt), .match(match)
    );

    always #5 clk = ~clk;

    reg [63:0] ref_cnt;
    integer checks = 0, fail = 0, i;
    reg [63:0] exp_cnt, exp_snap;
    reg [63:0] rnd;

    task automatic do_step(
        input        p,
        input [63:0] pv,
        input        rl,
        input [31:0] cl,
        input [31:0] ch
    );
        begin
            exp_snap = ref_cnt;
            preset = p; preset_val = pv; read_lo = rl; cmp_lo = cl; cmp_hi = ch;
            @(posedge clk); #1;
            exp_cnt = p ? pv : (ref_cnt + 64'd1);
            checks = checks + 1;
            if (cnt !== exp_cnt) begin
                $display("FAIL cnt: got %016h exp %016h", cnt, exp_cnt); fail = 1;
            end
            if (rl && ({cnt_hi, cnt_lo} !== {exp_snap[63:32], exp_snap[31:0]})) begin
                $display("FAIL snapshot: got %016h exp %016h", {cnt_hi, cnt_lo}, exp_snap); fail = 1;
            end
            if (match !== (exp_cnt == {ch, cl})) begin
                $display("FAIL match: got %b exp %b", match, (exp_cnt == {ch, cl})); fail = 1;
            end
            ref_cnt = exp_cnt;
        end
    endtask

    initial begin
        // 复位：比较值先设为非 0，避免复位态恰好命中
        cmp_lo = 32'hFFFF_FFFF; cmp_hi = 32'h0;
        repeat (2) @(posedge clk); #1;
        ref_cnt = 64'h0;
        $display("CASE1 reset: cnt=%016h snap=%016h match=%b", cnt, {cnt_hi, cnt_lo}, match);
        checks = checks + 1;
        if (cnt !== 64'h0 || {cnt_hi, cnt_lo} !== 64'h0 || match !== 1'b0) fail = 1;
        rst_n = 1'b1;

        // 预置到 0xFFFF_FFFE，比较点为 0xFFFF_FFFF
        do_step(1'b1, 64'h0000_0000_FFFF_FFFE, 1'b0, 32'hFFFF_FFFF, 32'h0000_0000);
        $display("CASE2 preset near carry: cnt=%016h match=%b", cnt, match);
        do_step(1'b0, 64'h0, 1'b1, 32'hFFFF_FFFF, 32'h0000_0000);
        $display("CASE3 match at FFFFFFFF: cnt=%016h snap=%016h match=%b", cnt, {cnt_hi, cnt_lo}, match);
        if (match !== 1'b1) fail = 1;

        // 跨越 32 位进位：在进位这一拍读低字，snapshot 锁住进位前的完整 64 位值
        do_step(1'b0, 64'h0, 1'b1, 32'hFFFF_FFFF, 32'h0000_0000);
        $display("CASE4 carry across 32-bit boundary: cnt=%016h snap=%016h match=%b", cnt, {cnt_hi, cnt_lo}, match);
        if (cnt !== 64'h0000_0001_0000_0000) fail = 1;
        if ({cnt_hi, cnt_lo} !== 64'h0000_0000_FFFF_FFFF) fail = 1;
        // 非原子读取反例：若先读低字再读高字，跨进位拼出的假值
        $display("CASE4 naive torn read would be %016h (neither old nor new)", {cnt[63:32], 32'hFFFF_FFFF});

        // 500 拍随机激励：随机 preset、read_lo 与比较值
        for (i = 0; i < 500; i = i + 1) begin
            rnd = {$random, $random};
            do_step($random % 8 == 0, rnd, $random % 3 == 0, rnd[31:0], rnd[63:32]);
        end
        $display("RESULT=%s checks=%0d", (fail ? "FAIL" : "PASS"), checks);
        $finish;
    end
endmodule
