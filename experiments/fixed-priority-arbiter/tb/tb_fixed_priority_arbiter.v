`timescale 1ns/1ps
// 自校验 TB：独立参考模型逐拍对拍 + 同拍请求/保持/交接定向 + 多主随机 + 长期高压饥饿 + 多授权阴性对照
module tb_fixed_priority_arbiter;
    localparam N = 4;

    reg  clk = 1'b0;
    always #5 clk = ~clk;

    reg          rst_n;
    reg  [N-1:0] req;
    wire [N-1:0] grant;
    wire [N-1:0] owner;
    wire         locked;

    fixed_priority_arbiter #(.N(N)) dut (
        .clk    (clk),
        .rst_n  (rst_n),
        .req    (req),
        .grant  (grant),
        .owner  (owner),
        .locked (locked)
    );

    // 阴性对照：多授权故障仲裁器（只看组合输出，不接时钟）
    wire [N-1:0] bad_grant;
    bad_arbiter_multi_grant #(.N(N)) bad (
        .req   (req),
        .grant (bad_grant)
    );

    // 独立参考模型状态：只按契约（固定优先级 + 持有者请求不撤不换人）推期望
    reg          m_locked;
    reg  [N-1:0] m_owner;

    integer checks = 0;
    integer fails  = 0;
    integer hold_cycles = 0;
    integer preempt_blocked_cycles = 0;

    // 参考优先级链：编号越小优先级越高
    function [N-1:0] ref_pick;
        input [N-1:0] r;
        integer j;
        reg h;
        begin
            ref_pick = {N{1'b0}};
            h = 1'b0;
            for (j = 0; j < N; j = j + 1) begin
                ref_pick[j] = r[j] & ~h;
                h = h | r[j];
            end
        end
    endfunction

    // 参考授权：持有者仍在请求则保持，否则当拍按优先级选
    function [N-1:0] ref_grant;
        input [N-1:0] r;
        input         lk;
        input [N-1:0] own;
        begin
            if (lk && (|(r & own)))
                ref_grant = own;
            else
                ref_grant = ref_pick(r);
        end
    endfunction

    // onehot0 判据：全 0 或恰好一位为 1
    function onehot0;
        input [N-1:0] v;
        reg [N-1:0] one;
        begin
            one = {{(N-1){1'b0}}, 1'b1};
            onehot0 = ((v & (v - one)) == {N{1'b0}});
        end
    endfunction

    task chk;
        input cond;
        begin
            checks = checks + 1;
            if (!cond) begin
                fails = fails + 1;
                $display("FAIL t=%0t req=%b grant=%b locked=%b owner=%b exp_locked=%b exp_owner=%b",
                         $time, req, grant, locked, owner, m_locked, m_owner);
            end
        end
    endtask

    task do_reset;
        begin
            @(negedge clk);
            rst_n = 1'b0;
            req   = {N{1'b0}};
            @(posedge clk);
            #1;
            chk((grant == {N{1'b0}}) && (locked == 1'b0) && (owner == {N{1'b0}}));
            m_locked = 1'b0;
            m_owner  = {N{1'b0}};
            @(negedge clk);
            rst_n = 1'b1;
        end
    endtask

    // 一个测试拍：下降沿改请求（避开上升沿竞争），当拍 #1 检查组合输出，上升沿后检查锁存态
    task drive_cycle;
        input  [N-1:0] r;
        output [N-1:0] g;
        reg [N-1:0] exp;
        reg blocked;
        reg seen_owner;
        integer kk;
        begin
            @(negedge clk);
            req = r;
            #1;
            exp = ref_grant(r, m_locked, m_owner);

            chk(onehot0(grant));                                   // 互斥断言：至多一位 grant
            chk((grant & ~r) == {N{1'b0}});                        // grant 只能发给请求者
            chk((|r) == (|grant));                                 // 不漏发：有请求就当拍有 grant
            chk(grant == exp);                                     // 与独立参考模型逐拍一致

            if (m_locked && (|(r & m_owner))) begin
                chk(grant == m_owner);                             // 保持断言：持有者不撤请求不换人
                hold_cycles = hold_cycles + 1;
                blocked = 1'b0;
                seen_owner = 1'b0;
                for (kk = 0; kk < N; kk = kk + 1) begin
                    if (!seen_owner && r[kk] && !m_owner[kk])
                        blocked = 1'b1;                            // 更高优先级者在等待却被保持挡住
                    if (m_owner[kk])
                        seen_owner = 1'b1;
                end
                if (blocked)
                    preempt_blocked_cycles = preempt_blocked_cycles + 1;
            end

            @(posedge clk);
            #1;
            chk(locked == (|exp));                                 // 锁存态：有 grant 即锁定
            chk(owner == exp);                                     // 锁存态：owner 等于本拍赢家

            if (exp != {N{1'b0}}) begin
                m_locked = 1'b1;
                m_owner  = exp;
            end else begin
                m_locked = 1'b0;
                m_owner  = {N{1'b0}};
            end
            g = exp;
        end
    endtask

    reg  [31:0] lfsr;
    reg  [N-1:0] g;
    integer idx;
    integer c0, h0, p0;
    integer r_m0, r_m1, r_m2, r_m3;
    integer s_m0, s_m1, s_m2, s_m3;
    integer bad_cycles, bad_flag, bad_checks, bad_one_req;

    initial begin
        rst_n = 1'b0;
        req   = {N{1'b0}};
        m_locked = 1'b0;
        m_owner  = {N{1'b0}};

        // ---------------- PHASE 1: 同拍请求 + 同拍交接 ----------------
        c0 = checks; h0 = hold_cycles; p0 = preempt_blocked_cycles;
        do_reset();
        drive_cycle(4'b0000, g);
        chk(g == 4'b0000);
        drive_cycle(4'b1111, g);                 // 四个主同拍一起请求
        chk(g == 4'b0001);                       // 当拍直接选最高优先级 m0
        $display("DIR same_cycle req=1111 -> grant=%b (m0, 未等下一拍)", g);
        drive_cycle(4'b1111, g);                 // m0 保持请求，继续持有
        chk(g == 4'b0001);
        drive_cycle(4'b1110, g);                 // m0 当拍撤请求，当拍交给 m1
        chk(g == 4'b0010);
        $display("DIR handoff req=1110 after m0 drop -> grant=%b (m1, 同拍交接)", g);
        drive_cycle(4'b1100, g);                 // m1 撤，m2 得
        chk(g == 4'b0100);
        drive_cycle(4'b1000, g);                 // 只剩 m3
        chk(g == 4'b1000);
        drive_cycle(4'b0000, g);                 // 全部撤请求
        chk(g == 4'b0000);
        $display("PHASE same_cycle: cycles=7 checks=%0d fails=%0d hold_cycles=%0d preempt_blocked=%0d",
                 checks - c0, fails, hold_cycles - h0, preempt_blocked_cycles - p0);

        // ---------------- PHASE 2: grant 保持定向 ----------------
        c0 = checks; h0 = hold_cycles; p0 = preempt_blocked_cycles;
        do_reset();
        drive_cycle(4'b0100, g);                 // m2 单独请求
        chk(g == 4'b0100);
        drive_cycle(4'b0101, g);                 // m0 后来插队，但 m2 不撤请求 -> 仍归 m2
        chk(g == 4'b0100);
        $display("DIR hold req=0101 while m2 owns -> grant=%b (m0 插队不抢占)", g);
        drive_cycle(4'b1111, g);                 // m0/m1/m3 都来请求，m2 仍持有
        chk(g == 4'b0100);
        drive_cycle(4'b0010, g);                 // m2 撤请求，m1 当拍接手
        chk(g == 4'b0010);
        drive_cycle(4'b0011, g);                 // m0 插队，m1 不撤 -> 仍归 m1
        chk(g == 4'b0010);
        drive_cycle(4'b0001, g);                 // m1 撤，m0 接手
        chk(g == 4'b0001);
        drive_cycle(4'b1111, g);                 // m0 持有，其余全来也不换人
        chk(g == 4'b0001);
        drive_cycle(4'b0000, g);
        chk(g == 4'b0000);
        $display("PHASE hold: cycles=8 checks=%0d fails=%0d hold_cycles=%0d preempt_blocked=%0d",
                 checks - c0, fails, hold_cycles - h0, preempt_blocked_cycles - p0);

        // ---------------- PHASE 3: 多主随机请求 + 断言 ----------------
        c0 = checks; h0 = hold_cycles; p0 = preempt_blocked_cycles;
        do_reset();
        lfsr = 32'hC0FFEE42;                     // 固定种子，可复现
        r_m0 = 0; r_m1 = 0; r_m2 = 0; r_m3 = 0;
        for (idx = 0; idx < 2000; idx = idx + 1) begin
            lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
            lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
            lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
            lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
            drive_cycle(lfsr[3:0], g);
            if (g[0]) r_m0 = r_m0 + 1;
            if (g[1]) r_m1 = r_m1 + 1;
            if (g[2]) r_m2 = r_m2 + 1;
            if (g[3]) r_m3 = r_m3 + 1;
        end
        chk((r_m0 + r_m1 + r_m2 + r_m3) > 0);
        $display("PHASE random: seed=C0FFEE42 cycles=2000 checks=%0d fails=%0d grants_m0=%0d grants_m1=%0d grants_m2=%0d grants_m3=%0d hold_cycles=%0d preempt_blocked=%0d",
                 checks - c0, fails, r_m0, r_m1, r_m2, r_m3, hold_cycles - h0, preempt_blocked_cycles - p0);

        // ---------------- PHASE 4: 长期高压饥饿反例 ----------------
        c0 = checks; h0 = hold_cycles; p0 = preempt_blocked_cycles;
        do_reset();
        s_m0 = 0; s_m1 = 0; s_m2 = 0; s_m3 = 0;
        for (idx = 0; idx < 3000; idx = idx + 1) begin
            drive_cycle(4'b1111, g);             // 四个主全程一起压请求
            if (g[0]) s_m0 = s_m0 + 1;
            if (g[1]) s_m1 = s_m1 + 1;
            if (g[2]) s_m2 = s_m2 + 1;
            if (g[3]) s_m3 = s_m3 + 1;
        end
        chk((s_m0 == 3000) && (s_m1 == 0) && (s_m2 == 0) && (s_m3 == 0));
        $display("PHASE starve: req=1111 cycles=3000 checks=%0d fails=%0d grants_m0=%0d grants_m1=%0d grants_m2=%0d grants_m3=%0d starved_masters=3",
                 checks - c0, fails, s_m0, s_m1, s_m2, s_m3);

        // ---------------- PHASE 5: 多授权故障对照（阴性） ----------------
        do_reset();
        lfsr = 32'h5EED1234;
        bad_cycles = 0; bad_flag = 0; bad_checks = 0; bad_one_req = 0;
        for (idx = 0; idx < 256; idx = idx + 1) begin
            lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
            lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
            lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
            lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
            @(negedge clk);
            req = lfsr[3:0];
            #1;
            bad_checks = bad_checks + 1;
            if (!onehot0(bad_grant)) begin
                bad_cycles = bad_cycles + 1;
                bad_flag   = bad_flag + 1;       // onehot0 断言当场抓住
            end
            if (onehot0(bad_grant) && (|bad_grant))
                bad_one_req = bad_one_req + 1;
        end
        chk((bad_cycles > 0) && (bad_flag == bad_cycles));
        $display("PHASE mutant: seed=5EED1234 cycles=%0d multi_grant_cycles=%0d flagged_by_onehot0=%0d single_grant_cycles=%0d",
                 bad_checks, bad_cycles, bad_flag, bad_one_req);
        @(negedge clk);
        req = 4'b1111;
        #1;
        $display("MUTANT req=1111 -> bad_grant=%b onehot0=%0d (四主同时被授权)", bad_grant, onehot0(bad_grant));
        @(posedge clk);
        #1;
        req = 4'b0000;

        $display("RESULT=%s checks=%0d fails=%0d",
                 (fails == 0) ? "PASS" : "FAIL", checks, fails);
        if (fails == 0)
            $finish;
        else
            $stop;
    end
endmodule
