`timescale 1ns/1ps
// 自校验 TB：轮询仲裁器（DUT）逐拍对拍参考模型 + 对照固定优先级与「指针卡死」阴性对照。
// 阶段：
//   1 定向：指针更新点、回绕与当拍交接（三方同激励）；
//   2 同负载：4 个主各自跑「拿到授权后歇 1 拍再重新请求」的闭环事务模型（各 DUT 独立一套模型），
//     同一负载形状下比较 grant 顺序、每主授权次数、最大等待拍数与公平判据；
//   3 突发：4 主同时拉高 10 拍、同时撤 2 拍共 40 个突发（开环同激励），比较每突发赢家与等待突发数；
//   4 阴性对照：指针卡死的轮询跑同负载，公平性检查必须把它抓出来。
module tb_round_robin_arbiter;
    localparam N = 4;

    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg          rst_n;
    reg  [N-1:0] req_rr, req_fp, req_mut;

    wire [N-1:0] rr_grant, rr_owner, rr_ptr;
    wire         rr_locked;
    wire [N-1:0] fp_grant, fp_owner;
    wire         fp_locked;
    wire [N-1:0] mut_grant, mut_owner, mut_ptr;
    wire         mut_locked;

    round_robin_arbiter #(.N(N)) dut (
        .clk    (clk),
        .rst_n  (rst_n),
        .req    (req_rr),
        .grant  (rr_grant),
        .owner  (rr_owner),
        .locked (rr_locked),
        .ptr    (rr_ptr)
    );

    // 对照 1：固定优先级仲裁器（R045 同款端口契约，选人规则换成固定次序）
    fixed_priority_arbiter #(.N(N)) ctrl_fp (
        .clk    (clk),
        .rst_n  (rst_n),
        .req    (req_fp),
        .grant  (fp_grant),
        .owner  (fp_owner),
        .locked (fp_locked)
    );

    // 对照 2：阴性对照——授权后不推进指针的轮询仲裁器
    bad_rr_stuck_pointer #(.N(N)) ctrl_bad (
        .clk    (clk),
        .rst_n  (rst_n),
        .req    (req_mut),
        .grant  (mut_grant),
        .owner  (mut_owner),
        .locked (mut_locked),
        .ptr    (mut_ptr)
    );

    // 独立参考模型状态（只跟轮询 DUT）：只按「轮询选人 + 持有者不撤不换 + 授权沿推指针」推期望
    reg          m_locked;
    reg  [N-1:0] m_owner;
    reg  [N-1:0] m_ptr;

    integer checks = 0;
    integer fails  = 0;

    // 授权计数 c_* 与「请求中但未获授权」连续拍数 s_* / 最大跨度 ms_*
    integer c_rr [0:N-1];
    integer c_fp [0:N-1];
    integer c_mt [0:N-1];
    integer s_rr [0:N-1];
    integer ms_rr [0:N-1];
    integer s_fp [0:N-1];
    integer ms_fp [0:N-1];
    integer s_mt [0:N-1];
    integer ms_mt [0:N-1];

    // 同负载闭环事务模型：holdoff=0 表示本拍在请求；某主本拍被授权 -> 下一拍歇 1 拍（holdoff=1）
    integer ho_rr [0:N-1];
    integer ho_fp [0:N-1];
    integer ho_mt [0:N-1];

    // ---------------- 契约函数（按定义独立写，不抄 RTL 写法） ----------------
    function [N-1:0] lowest_one;
        input [N-1:0] v;
        integer j;
        reg h;
        begin
            lowest_one = {N{1'b0}};
            h = 1'b0;
            for (j = 0; j < N; j = j + 1) begin
                lowest_one[j] = v[j] & ~h;
                h = h | v[j];
            end
        end
    endfunction

    function [N-1:0] ref_pick;
        input [N-1:0] r;
        input [N-1:0] p;
        reg [N-1:0] m;
        begin
            m = r & ~(p - {{(N-1){1'b0}}, 1'b1});   // 指针位及其之后
            if (|m)
                ref_pick = lowest_one(m);
            else
                ref_pick = lowest_one(r);            // 高位段为空 -> 回绕
        end
    endfunction

    function [N-1:0] ref_grant;
        input [N-1:0] r;
        input         lk;
        input [N-1:0] own;
        input [N-1:0] p;
        begin
            if (lk && (|(r & own)))
                ref_grant = own;
            else
                ref_grant = ref_pick(r, p);
        end
    endfunction

    function [N-1:0] rotl1;
        input [N-1:0] g;
        begin
            rotl1 = (g << 1) | (g >> (N - 1));
        end
    endfunction

    function onehot0;
        input [N-1:0] v;
        reg [N-1:0] one;
        begin
            one = {{(N-1){1'b0}}, 1'b1};
            onehot0 = ((v & (v - one)) == {N{1'b0}});
        end
    endfunction

    function integer max4;
        input integer a, b, c, d;
        integer m;
        begin
            m = a;
            if (b > m) m = b;
            if (c > m) m = c;
            if (d > m) m = d;
            max4 = m;
        end
    endfunction

    function integer min4;
        input integer a, b, c, d;
        integer m;
        begin
            m = a;
            if (b < m) m = b;
            if (c < m) m = c;
            if (d < m) m = d;
            min4 = m;
        end
    endfunction

    function integer starved4;
        input integer a, b, c, d;
        begin
            starved4 = (a == 0) + (b == 0) + (c == 0) + (d == 0);
        end
    endfunction

    // 公平判据：四个主都拿到过授权，且授权次数极差 <= 1
    function integer fair4;
        input integer a, b, c, d;
        begin
            fair4 = ((min4(a, b, c, d) > 0) && ((max4(a, b, c, d) - min4(a, b, c, d)) <= 1)) ? 1 : 0;
        end
    endfunction

    function integer win_idx;
        input [N-1:0] g;
        begin
            if (g[0])      win_idx = 0;
            else if (g[1]) win_idx = 1;
            else if (g[2]) win_idx = 2;
            else if (g[3]) win_idx = 3;
            else           win_idx = -1;
        end
    endfunction

    task chk;
        input cond;
        begin
            checks = checks + 1;
            if (!cond) begin
                fails = fails + 1;
                $display("FAIL t=%0t req_rr=%b rr_grant=%b rr_locked=%b rr_owner=%b rr_ptr=%b exp_owner=%b exp_ptr=%b",
                         $time, req_rr, rr_grant, rr_locked, rr_owner, rr_ptr, m_owner, m_ptr);
            end
        end
    endtask

    task reset_metrics;
        integer k;
        begin
            for (k = 0; k < N; k = k + 1) begin
                c_rr[k] = 0; c_fp[k] = 0; c_mt[k] = 0;
                s_rr[k] = 0; ms_rr[k] = 0;
                s_fp[k] = 0; ms_fp[k] = 0;
                s_mt[k] = 0; ms_mt[k] = 0;
                ho_rr[k] = 0; ho_fp[k] = 0; ho_mt[k] = 0;
            end
        end
    endtask

    task do_reset;
        begin
            @(negedge clk);
            rst_n   = 1'b0;
            req_rr  = {N{1'b0}};
            req_fp  = {N{1'b0}};
            req_mut = {N{1'b0}};
            @(posedge clk);
            #1;
            chk((rr_grant == 0) && (rr_locked == 1'b0) && (rr_owner == 0) && (rr_ptr == 4'b0001));
            chk((fp_grant == 0) && (fp_locked == 1'b0) && (fp_owner == 0));
            chk((mut_grant == 0) && (mut_locked == 1'b0) && (mut_owner == 0) && (mut_ptr == 4'b0001));
            m_locked = 1'b0;
            m_owner  = {N{1'b0}};
            m_ptr    = 4'b0001;
            @(negedge clk);
            rst_n = 1'b1;
        end
    endtask

    // 一个测试拍：下降沿改请求（避开上升沿竞争）→ 当拍组合检查 → 上升沿后检查锁存态与指针
    task step3;
        input  [N-1:0] r_rr;
        input  [N-1:0] r_fp;
        input  [N-1:0] r_mut;
        output [N-1:0] g_rr;
        output [N-1:0] g_fp;
        output [N-1:0] g_mut;
        output [N-1:0] p_rr;
        reg    [N-1:0] exp;
        begin
            @(negedge clk);
            req_rr  = r_rr;
            req_fp  = r_fp;
            req_mut = r_mut;
            #1;
            exp = ref_grant(r_rr, m_locked, m_owner, m_ptr);

            // 轮询 DUT：互斥 / 只发请求者 / 不漏发 / 逐拍对拍 / 指针独热 / 保持
            chk(onehot0(rr_grant));
            chk((rr_grant & ~r_rr) == {N{1'b0}});
            chk((|r_rr) == (|rr_grant));
            chk(rr_grant == exp);
            chk(onehot0(rr_ptr) && (|rr_ptr));
            if (m_locked && (|(r_rr & m_owner)))
                chk(rr_grant == m_owner);

            // 固定优先级对照：互斥 / 只发请求者 / 不漏发
            chk(onehot0(fp_grant));
            chk((fp_grant & ~r_fp) == {N{1'b0}});
            chk((|r_fp) == (|fp_grant));

            // 阴性对照：互斥也要满足，指针必须一直卡在 0001（记录其缺陷）
            chk(onehot0(mut_grant));
            chk((mut_grant & ~r_mut) == {N{1'b0}});
            chk((|r_mut) == (|mut_grant));
            chk(mut_ptr == 4'b0001);

            g_rr  = rr_grant;
            g_fp  = fp_grant;
            g_mut = mut_grant;
            p_rr  = rr_ptr;

            @(posedge clk);
            #1;
            chk(rr_locked == (|exp));
            chk(rr_owner  == exp);
            // 指针更新点断言：本拍有新授权 -> 指针 = 赢家左旋一位；无授权 -> 指针保持
            chk(rr_ptr == ((|exp) ? rotl1(exp) : m_ptr));
            if (rr_locked)
                chk(rr_ptr == rotl1(rr_owner));

            if (|exp) begin
                m_locked = 1'b1;
                m_owner  = exp;
                m_ptr    = rotl1(exp);
            end else begin
                m_locked = 1'b0;
                m_owner  = {N{1'b0}};
            end
        end
    endtask

    // 累计一拍：授权次数 + 「请求中但未获授权」的连续拍数（等待跨度）
    task acc3;
        input [N-1:0] r_rr;
        input [N-1:0] r_fp;
        input [N-1:0] r_mut;
        input [N-1:0] g_rr;
        input [N-1:0] g_fp;
        input [N-1:0] g_mut;
        integer k;
        begin
            for (k = 0; k < N; k = k + 1) begin
                if (g_rr[k]) c_rr[k] = c_rr[k] + 1;
                if (r_rr[k] && !g_rr[k]) begin
                    s_rr[k] = s_rr[k] + 1;
                    if (s_rr[k] > ms_rr[k]) ms_rr[k] = s_rr[k];
                end else s_rr[k] = 0;

                if (g_fp[k]) c_fp[k] = c_fp[k] + 1;
                if (r_fp[k] && !g_fp[k]) begin
                    s_fp[k] = s_fp[k] + 1;
                    if (s_fp[k] > ms_fp[k]) ms_fp[k] = s_fp[k];
                end else s_fp[k] = 0;

                if (g_mut[k]) c_mt[k] = c_mt[k] + 1;
                if (r_mut[k] && !g_mut[k]) begin
                    s_mt[k] = s_mt[k] + 1;
                    if (s_mt[k] > ms_mt[k]) ms_mt[k] = s_mt[k];
                end else s_mt[k] = 0;
            end
        end
    endtask

    // 闭环事务模型推进：本拍被授权 -> 下一拍 holdoff=1（歇一拍）；否则倒计数
    task holdoff_next;
        input [N-1:0] g_rr;
        input [N-1:0] g_fp;
        input [N-1:0] g_mut;
        integer k;
        begin
            for (k = 0; k < N; k = k + 1) begin
                if (g_rr[k])              ho_rr[k] = 1;
                else if (ho_rr[k] > 0)    ho_rr[k] = ho_rr[k] - 1;
                if (g_fp[k])              ho_fp[k] = 1;
                else if (ho_fp[k] > 0)    ho_fp[k] = ho_fp[k] - 1;
                if (g_mut[k])             ho_mt[k] = 1;
                else if (ho_mt[k] > 0)    ho_mt[k] = ho_mt[k] - 1;
            end
        end
    endtask

    function [N-1:0] req_from_ho;
        input integer h0, h1, h2, h3;
        begin
            req_from_ho[0] = (h0 == 0);
            req_from_ho[1] = (h1 == 0);
            req_from_ho[2] = (h2 == 0);
            req_from_ho[3] = (h3 == 0);
        end
    endfunction

    reg  [N-1:0] r, g1, g2, g3, p;
    integer t, b, k, c0;
    integer ord_rr [0:7];
    integer ord_fp [0:7];
    integer bw_rr [0:N-1];
    integer bw_fp [0:N-1];
    integer wq_rr [0:N-1];
    integer wq_fp [0:N-1];
    integer mw_rr [0:N-1];
    integer mw_fp [0:N-1];
    integer bg_rr [0:N-1];
    integer bg_fp [0:N-1];
    integer rr_fair, fp_fair, mt_fair;
    integer rr_starved, fp_starved, mt_starved;
    integer rr_mstr, fp_mstr, mt_mstr;
    integer rr_bwait, fp_bwait;
    reg [N-1:0] d1, d2, d3;

    initial begin
        rst_n   = 1'b0;
        req_rr  = {N{1'b0}};
        req_fp  = {N{1'b0}};
        req_mut = {N{1'b0}};
        m_locked = 1'b0;
        m_owner  = {N{1'b0}};
        m_ptr    = 4'b0001;

        // ================= PHASE 1: 定向——指针更新点、回绕与同拍交接 =================
        c0 = checks;
        reset_metrics();
        do_reset();
        step3(4'b0000, 4'b0000, 4'b0000, g1, g2, g3, p); chk(g1 == 4'b0000); chk(p == 4'b0001);
        step3(4'b0100, 4'b0100, 4'b0100, g1, g2, g3, p); chk(g1 == 4'b0100);
        $display("DIR m2_only: req=0100 -> grant=%b (m2 独占), 授权沿之后 ptr 指向 m3", g1);
        step3(4'b0000, 4'b0000, 4'b0000, g1, g2, g3, p);
        chk(g1 == 4'b0000);
        chk(p == 4'b1000);
        step3(4'b1111, 4'b1111, 4'b1111, d1, g2, g3, p);
        chk(d1 == 4'b1000);
        $display("DIR ptr_after_m2: 撤请求后 req=1111 -> grant=%b (m3 起步，不是回到 m0)", d1);
        step3(4'b1000, 4'b1000, 4'b1000, d1, g2, g3, p); chk(d1 == 4'b1000);
        step3(4'b0000, 4'b0000, 4'b0000, g1, g2, g3, p);
        step3(4'b1111, 4'b1111, 4'b1111, d1, g2, g3, p);
        chk(d1 == 4'b0001);
        $display("DIR wrap_after_m3: req=1111 -> grant=%b (m3 之后回绕到 m0)", d1);
        step3(4'b1111, 4'b1111, 4'b1111, d2, g2, g3, p);
        chk(d2 == 4'b0001);
        chk(p == 4'b0010);
        step3(4'b1110, 4'b1110, 4'b1110, d3, g2, g3, p);
        chk(d3 == 4'b0010);
        $display("DIR handoff: req=1110 (m0 撤请求) -> grant=%b (m1 当拍接手)", d3);
        step3(4'b1100, 4'b1100, 4'b1100, d1, g2, g3, p); chk(d1 == 4'b0100);
        step3(4'b0000, 4'b0000, 4'b0000, g1, g2, g3, p);
        $display("PHASE directed: cycles=11 checks=%0d fails=%0d", checks - c0, fails);

        // ================= PHASE 2: 同负载（闭环：4 主各拿授权后歇 1 拍再请求，各 DUT 独立一套模型） =================
        c0 = checks;
        reset_metrics();
        do_reset();
        for (t = 0; t < 400; t = t + 1) begin
            step3(req_from_ho(ho_rr[0], ho_rr[1], ho_rr[2], ho_rr[3]),
                  req_from_ho(ho_fp[0], ho_fp[1], ho_fp[2], ho_fp[3]),
                  req_from_ho(ho_mt[0], ho_mt[1], ho_mt[2], ho_mt[3]),
                  g1, g2, g3, p);
            if (t < 8) begin
                ord_rr[t] = win_idx(g1);
                ord_fp[t] = win_idx(g2);
            end
            acc3(req_rr, req_fp, req_mut, g1, g2, g3);
            holdoff_next(g1, g2, g3);
        end
        rr_starved = starved4(c_rr[0], c_rr[1], c_rr[2], c_rr[3]);
        fp_starved = starved4(c_fp[0], c_fp[1], c_fp[2], c_fp[3]);
        mt_starved = starved4(c_mt[0], c_mt[1], c_mt[2], c_mt[3]);
        rr_fair = fair4(c_rr[0], c_rr[1], c_rr[2], c_rr[3]);
        fp_fair = fair4(c_fp[0], c_fp[1], c_fp[2], c_fp[3]);
        mt_fair = fair4(c_mt[0], c_mt[1], c_mt[2], c_mt[3]);
        rr_mstr = max4(ms_rr[0], ms_rr[1], ms_rr[2], ms_rr[3]);
        fp_mstr = max4(ms_fp[0], ms_fp[1], ms_fp[2], ms_fp[3]);
        mt_mstr = max4(ms_mt[0], ms_mt[1], ms_mt[2], ms_mt[3]);
        chk(rr_fair == 1);            // 轮询：同负载下公平
        chk(rr_mstr <= (N - 1));      // 轮询：最大等待拍数 <= N-1
        chk(fp_fair == 0);            // 对照：固定优先级在同负载下不公平
        chk(mt_fair == 0);            // 公平检查能抓住指针卡死的轮询

        $write("ORDER same_load rr first8=");
        for (k = 0; k < 8; k = k + 1) $write("m%0d%s", ord_rr[k], (k < 7) ? "," : "\n");
        $write("ORDER same_load fp first8=");
        for (k = 0; k < 8; k = k + 1) $write("m%0d%s", ord_fp[k], (k < 7) ? "," : "\n");

        $display("PHASE same_load_rr: cycles=400 checks=%0d fails=%0d", checks - c0, fails);
        $display("  grants m0..m3=%0d/%0d/%0d/%0d max_wait_cycles=%0d starved=%0d fair=%s",
                 c_rr[0], c_rr[1], c_rr[2], c_rr[3], rr_mstr, rr_starved, rr_fair ? "PASS" : "FAIL");
        $display("PHASE same_load_fp: cycles=400");
        $display("  grants m0..m3=%0d/%0d/%0d/%0d max_wait_cycles=%0d starved=%0d fair=%s",
                 c_fp[0], c_fp[1], c_fp[2], c_fp[3], fp_mstr, fp_starved, fp_fair ? "PASS" : "FAIL");
        $display("PHASE mutant_stuck_ptr: cycles=400");
        $display("  grants m0..m3=%0d/%0d/%0d/%0d max_wait_cycles=%0d starved=%0d fair=%s flagged=%0d",
                 c_mt[0], c_mt[1], c_mt[2], c_mt[3], mt_mstr, mt_starved, mt_fair ? "PASS" : "FAIL", mt_fair ? 0 : 1);

        // ================= PHASE 3: 突发（4 主同时拉高 10 拍，同时撤 2 拍，共 40 个突发，开环同激励） =================
        // （这一阶段 metrics 仍沿用；同负载阶段的 c_fp/c_mt 已打印完毕，这里重新清零单独累计）
        c0 = checks;
        reset_metrics();
        for (k = 0; k < N; k = k + 1) begin
            bw_rr[k] = 0; bw_fp[k] = 0;
            wq_rr[k] = 0; wq_fp[k] = 0;
            mw_rr[k] = 0; mw_fp[k] = 0;
        end
        do_reset();
        for (b = 0; b < 40; b = b + 1) begin
            for (k = 0; k < N; k = k + 1) begin
                bg_rr[k] = 0; bg_fp[k] = 0;
            end
            for (k = 0; k < 10; k = k + 1) begin
                step3(4'b1111, 4'b1111, 4'b1111, g1, g2, g3, p);
                acc3(4'b1111, 4'b1111, 4'b1111, g1, g2, g3);
                if (g1[0]) bg_rr[0] = bg_rr[0] + 1;
                if (g1[1]) bg_rr[1] = bg_rr[1] + 1;
                if (g1[2]) bg_rr[2] = bg_rr[2] + 1;
                if (g1[3]) bg_rr[3] = bg_rr[3] + 1;
                if (g2[0]) bg_fp[0] = bg_fp[0] + 1;
                if (g2[1]) bg_fp[1] = bg_fp[1] + 1;
                if (g2[2]) bg_fp[2] = bg_fp[2] + 1;
                if (g2[3]) bg_fp[3] = bg_fp[3] + 1;
            end
            for (k = 0; k < 2; k = k + 1) begin
                step3(4'b0000, 4'b0000, 4'b0000, g1, g2, g3, p);
                acc3(4'b0000, 4'b0000, 4'b0000, g1, g2, g3);
            end
            // 突发收账：本突发赢了 -> wins+1 并结算等待突发数；没赢 -> 等待突发数 +1
            for (k = 0; k < N; k = k + 1) begin
                if (bg_rr[k] > 0) begin
                    bw_rr[k] = bw_rr[k] + 1;
                    if (wq_rr[k] > mw_rr[k]) mw_rr[k] = wq_rr[k];
                    wq_rr[k] = 0;
                end else wq_rr[k] = wq_rr[k] + 1;

                if (bg_fp[k] > 0) begin
                    bw_fp[k] = bw_fp[k] + 1;
                    if (wq_fp[k] > mw_fp[k]) mw_fp[k] = wq_fp[k];
                    wq_fp[k] = 0;
                end else wq_fp[k] = wq_fp[k] + 1;
            end
        end
        // 收尾：到 400 拍结束仍没赢过的等待突发数也要计入（没赢过 = 本段激励内无上界）
        for (k = 0; k < N; k = k + 1) begin
            if (wq_rr[k] > mw_rr[k]) mw_rr[k] = wq_rr[k];
            if (wq_fp[k] > mw_fp[k]) mw_fp[k] = wq_fp[k];
        end
        rr_bwait = max4(mw_rr[0], mw_rr[1], mw_rr[2], mw_rr[3]);
        fp_bwait = max4(mw_fp[0], mw_fp[1], mw_fp[2], mw_fp[3]);
        rr_starved = starved4(bw_rr[0], bw_rr[1], bw_rr[2], bw_rr[3]);
        fp_starved = starved4(bw_fp[0], bw_fp[1], bw_fp[2], bw_fp[3]);
        chk((bw_rr[0] == 10) && (bw_rr[1] == 10) && (bw_rr[2] == 10) && (bw_rr[3] == 10));
        chk(rr_bwait <= (N - 1));                              // 轮询：等待突发数 <= N-1
        chk((rr_bwait * 12) <= ((N - 1) * 12));                // 轮询：等待拍数 <= 3 x 12 = 36
        chk(fp_starved == 3);                                  // 对照：固定优先级同场景 3 主全程 0 授权

        $display("PHASE burst_rr: bursts=40 cycles=480 checks=%0d fails=%0d", checks - c0, fails);
        $display("  bursts_won=%0d/%0d/%0d/%0d grants=%0d/%0d/%0d/%0d max_wait_bursts=%0d max_wait_cycles=%0d starved=%0d",
                 bw_rr[0], bw_rr[1], bw_rr[2], bw_rr[3], c_rr[0], c_rr[1], c_rr[2], c_rr[3], rr_bwait, rr_bwait * 12, rr_starved);
        $display("PHASE burst_fp: bursts=40 cycles=480");
        $display("  bursts_won=%0d/%0d/%0d/%0d grants=%0d/%0d/%0d/%0d max_wait_bursts=%0d max_wait_cycles=%0d starved=%0d",
                 bw_fp[0], bw_fp[1], bw_fp[2], bw_fp[3], c_fp[0], c_fp[1], c_fp[2], c_fp[3], fp_bwait, fp_bwait * 12, fp_starved);

        $display("RESULT=%s checks=%0d fails=%0d",
                 (fails == 0) ? "PASS" : "FAIL", checks, fails);
        if (fails == 0)
            $finish;
        else
            $stop;
    end
endmodule
