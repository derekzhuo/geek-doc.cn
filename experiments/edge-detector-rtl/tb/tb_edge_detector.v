`timescale 1ns/1ps

module tb_edge_detector;
    reg        clk    = 1'b0;
    reg        rst_n  = 1'b0;
    reg        async_in = 1'b0;

    wire       sync_level;
    wire       rise_pulse;
    wire       fall_pulse;
    wire       prev_async;
    wire       direct_rise;
    wire       direct_fall;

    edge_detector #(.SYNC_STAGES(2)) dut (
        .clk        (clk),
        .rst_n      (rst_n),
        .async_in   (async_in),
        .sync_level (sync_level),
        .rise_pulse (rise_pulse),
        .fall_pulse (fall_pulse)
    );

    edge_detector_direct dut_direct (
        .clk         (clk),
        .rst_n       (rst_n),
        .async_in    (async_in),
        .prev_async  (prev_async),
        .direct_rise (direct_rise),
        .direct_fall (direct_fall)
    );

    always #5 clk = ~clk;   // 10 ns 周期，上升沿在 5, 15, 25, ...

    // 独立参考模型：把每个采样沿的输入排成 4 位历史，sync_level 取 in[n-1]，
    // 边沿脉冲由 in[n-1] 与 in[n-2] 异或组合得出（与 DUT 的显式寄存器写法不同）。
    reg [3:0] ref_hist;
    always @(posedge clk) begin
        if (!rst_n)
            ref_hist <= 4'b0000;
        else
            ref_hist <= {ref_hist[2:0], async_in};
    end

    wire ref_level = ref_hist[1];
    wire ref_rise  = ref_hist[1] & ~ref_hist[2];
    wire ref_fall  = ~ref_hist[1] & ref_hist[2];

    integer checks       = 0;
    integer fails        = 0;
    integer direct_r_cnt = 0;
    integer direct_f_cnt = 0;
    integer sync_r_cnt   = 0;
    integer sync_f_cnt   = 0;
    integer rise_runs    = 0;
    integer fall_runs    = 0;
    integer max_rise_run = 0;
    integer max_fall_run = 0;
    integer rise_run     = 0;
    integer fall_run     = 0;
    integer rise_streak  = 0;
    integer fall_streak  = 0;

    always @(posedge direct_rise) direct_r_cnt = direct_r_cnt + 1;
    always @(posedge direct_fall) direct_f_cnt = direct_f_cnt + 1;
    always @(posedge rise_pulse)  sync_r_cnt   = sync_r_cnt + 1;
    always @(posedge fall_pulse)  sync_f_cnt   = sync_f_cnt + 1;

    task automatic charge(input integer tag);
        begin
            checks = checks + 1;
            if (sync_level !== ref_level || rise_pulse !== ref_rise || fall_pulse !== ref_fall
                || (rise_pulse & fall_pulse) !== 1'b0) begin
                fails = fails + 1;
                $display("FAIL CASE%0d t=%0t in=%b sync=%b/%b rise=%b/%b fall=%b/%b",
                         tag, $time, async_in, sync_level, ref_level,
                         rise_pulse, ref_rise, fall_pulse, ref_fall);
            end
            if (rise_pulse) rise_runs = rise_runs + 1;
            if (fall_pulse) fall_runs = fall_runs + 1;
            if (rise_pulse) rise_run = rise_run + 1; else rise_run = 0;
            if (fall_pulse) fall_run = fall_run + 1; else fall_run = 0;
            if (rise_run > max_rise_run) max_rise_run = rise_run;
            if (fall_run > max_fall_run) max_fall_run = fall_run;
        end
    endtask

    // 在 negedge 改变输入，posedge 后 1 ns 采样，避开仿真 delta 竞争
    task automatic drive_and_check(input d, input integer tag);
        begin
            @(negedge clk);
            async_in = d;
            @(posedge clk);
            #1;
            charge(tag);
        end
    endtask

    task automatic expect_eq(input integer tag, input got, input exp);
        begin
            checks = checks + 1;
            if (got !== exp) begin
                fails = fails + 1;
                $display("FAIL %0s t=%0t got=%b exp=%b", tag, $time, got, exp);
            end
        end
    endtask

    integer i;
    integer c_rise, c_fall, d_rise, d_fall;
    integer lfsr;
    reg     bit_v;

    initial begin
        $dumpfile("results/edge_detector.vcd");
        $dumpvars(0, tb_edge_detector);

        // ---------- CASE1：复位后初值，以及复位期间输入为高的清链行为 ----------
        @(negedge clk);
        async_in = 1'b1;              // 复位时输入拉高，同步链仍应清零
        @(posedge clk);
        #1;
        expect_eq(101, sync_level, 1'b0);
        expect_eq(102, rise_pulse, 1'b0);
        expect_eq(103, fall_pulse, 1'b0);
        @(negedge clk);
        rst_n = 1'b1;                 // 复位释放，输入保持 1：只应产生一次上升沿
        for (i = 0; i < 6; i = i + 1)
            drive_and_check(1'b1, 1);
        $display("CASE1 reset: sync_level=0 rise_pulse=0 fall_pulse=0; reset release with high input -> rise_pulses=%0d fall_pulses=%0d",
                 sync_r_cnt, sync_f_cnt);

        // ---------- CASE2：输入保持（电平不变不重复产生脉冲） ----------
        for (i = 0; i < 3; i = i + 1)
            drive_and_check(1'b0, 2);
        c_rise = sync_r_cnt; c_fall = sync_f_cnt;
        for (i = 0; i < 8; i = i + 1)
            drive_and_check(1'b1, 2);
        d_rise = sync_r_cnt - c_rise; d_fall = sync_f_cnt - c_fall;
        expect_eq(201, d_rise, 1);
        expect_eq(202, d_fall, 0);
        $display("CASE2 hold_high 8 cycles: rise=%0d fall=%0d", d_rise, d_fall);

        c_rise = sync_r_cnt; c_fall = sync_f_cnt;
        for (i = 0; i < 8; i = i + 1)
            drive_and_check(1'b0, 3);
        d_rise = sync_r_cnt - c_rise; d_fall = sync_f_cnt - c_fall;
        expect_eq(203, d_fall, 1);
        expect_eq(204, d_rise, 0);
        $display("CASE2 hold_low 8 cycles: rise=%0d fall=%0d", d_rise, d_fall);

        // ---------- CASE3：毛刺阴性对照（未同步直采误触发，同步后免疫） ----------
        for (i = 0; i < 3; i = i + 1)
            drive_and_check(1'b0, 4);
        c_rise = sync_r_cnt; d_rise = direct_r_cnt;
        @(negedge clk);
        #1; async_in = 1'b1;          // 1 ns 毛刺，完全落在两个采样沿之间
        #1; async_in = 1'b0;
        @(posedge clk);
        #1;
        charge(5);
        expect_eq(301, direct_r_cnt - d_rise, 1);
        expect_eq(302, sync_r_cnt - c_rise, 0);
        $display("CASE3 glitch_1ns: direct_rise_events=%0d sync_rise_pulses=%0d sync_level=%b",
                 direct_r_cnt - d_rise, sync_r_cnt - c_rise, sync_level);

        c_rise = sync_r_cnt; d_rise = direct_r_cnt;
        @(negedge clk);
        #1; async_in = 1'b1;          // 3 ns 毛刺，仍在半个时钟周期内收敛
        #3; async_in = 1'b0;
        @(posedge clk);
        #1;
        charge(6);
        expect_eq(303, direct_r_cnt - d_rise, 1);
        expect_eq(304, sync_r_cnt - c_rise, 0);
        $display("CASE3 glitch_3ns: direct_rise_events=%0d sync_rise_pulses=%0d sync_level=%b",
                 direct_r_cnt - d_rise, sync_r_cnt - c_rise, sync_level);

        // ---------- CASE4：连续边沿 0->1->0 与 1->0->1 ----------
        // 4a：每拍翻转，rise/fall 交替出现且宽度恰为一拍
        c_rise = sync_r_cnt; c_fall = sync_f_cnt;
        rise_runs = 0; fall_runs = 0; max_rise_run = 0; max_fall_run = 0;
        for (i = 0; i < 8; i = i + 1)
            drive_and_check(i % 2, 7);
        expect_eq(401, max_rise_run, 1);
        expect_eq(402, max_fall_run, 1);
        $display("CASE4 alternating 8 cycles: rise=%0d fall=%0d max_rise_run=%0d max_fall_run=%0d",
                 sync_r_cnt - c_rise, sync_f_cnt - c_fall, max_rise_run, max_fall_run);

        // 4b：0->1->0（高 1 拍、低 3 拍），1->0->1（低 1 拍、高 3 拍）
        for (i = 0; i < 3; i = i + 1) drive_and_check(1'b0, 8);
        c_rise = sync_r_cnt; c_fall = sync_f_cnt;
        drive_and_check(1'b1, 9);
        for (i = 0; i < 3; i = i + 1) drive_and_check(1'b0, 10);
        expect_eq(403, sync_r_cnt - c_rise, 1);
        expect_eq(404, sync_f_cnt - c_fall, 1);
        $display("CASE4b 0->1->0: rise=%0d fall=%0d", sync_r_cnt - c_rise, sync_f_cnt - c_fall);

        for (i = 0; i < 3; i = i + 1) drive_and_check(1'b1, 11);
        c_rise = sync_r_cnt; c_fall = sync_f_cnt;
        drive_and_check(1'b0, 11);
        for (i = 0; i < 3; i = i + 1) drive_and_check(1'b1, 12);
        expect_eq(405, sync_f_cnt - c_fall, 1);
        expect_eq(406, sync_r_cnt - c_rise, 1);
        $display("CASE4c 1->0->1: rise=%0d fall=%0d", sync_r_cnt - c_rise, sync_f_cnt - c_fall);

        // ---------- CASE5：高电平期间复位，清链后不误报边沿 ----------
        for (i = 0; i < 4; i = i + 1) drive_and_check(1'b1, 13);
        c_rise = sync_r_cnt; c_fall = sync_f_cnt;
        @(negedge clk);
        rst_n = 1'b0;
        @(posedge clk);
        #1;
        expect_eq(501, sync_level, 1'b0);
        expect_eq(502, rise_pulse, 1'b0);
        expect_eq(503, fall_pulse, 1'b0);
        @(negedge clk);
        rst_n = 1'b1;                  // 输入仍为 1，重新同步一次
        @(posedge clk);
        #1; charge(14);
        expect_eq(504, rise_pulse, 1'b0);
        $display("CASE5 reset_from_high: level=0 pulses_during_reset=%0d",
                 (sync_r_cnt - c_rise) + (sync_f_cnt - c_fall));

        // ---------- CASE6：200 拍伪随机输入对拍参考模型 ----------
        lfsr = 32'hA5A5_1234;
        for (i = 0; i < 200; i = i + 1) begin
            lfsr = (lfsr << 1) ^ ((lfsr >> 31) ? 32'h8020_001D : 32'h0);
            bit_v = lfsr[0];
            drive_and_check(bit_v, 15);
        end
        $display("CASE6 random 200 cycles: rise=%0d fall=%0d direct_rise=%0d direct_fall=%0d",
                 sync_r_cnt, sync_f_cnt, direct_r_cnt, direct_f_cnt);

        $display("RESULT=%s checks=%0d fails=%0d", (fails == 0) ? "PASS" : "FAIL", checks, fails);
        $finish;
    end
endmodule
