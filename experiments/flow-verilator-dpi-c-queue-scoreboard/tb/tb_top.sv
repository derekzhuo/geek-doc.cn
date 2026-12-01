// DPI-C 记分板 testbench（--no-timing 写法：时钟由 C++ main 翻转，
// 每个过程只有一个顶层时钟事件，激励在 negedge 驱动、posedge 采样）：
//   import 方向（SV 调 C++）：ref_reset / ref_push / ref_check / ref_remaining
//                            ref_error_count / ref_checksum
//   export 方向（C++ 回调 SV）：sv_report_mismatch
// 随机数用 xorshift32，种子由 +SEED= 给定，保证回归可复现。
module tb_top #(
    parameter int N_TXN = 1000
) (
    input  logic clk,
    output int   tb_status  // 0=PASS 1=FAIL，C++ main 读它作进程退出码
);
    // ---- DPI 导入：C++ 侧实现，SV 侧主动调用 ----
    import "DPI-C" function void ref_reset();
    import "DPI-C" function void ref_push(input int txn_id, input int data);
    // context：该函数内部要回调 SV export 任务，必须带上下文
    import "DPI-C" context function int ref_check(input int out_idx, input int got_data);
    import "DPI-C" function int  ref_remaining();
    import "DPI-C" function int  ref_error_count();
    import "DPI-C" function longint ref_checksum();

    // ---- DPI 导出：SV 侧实现，C++ 记分板发现错序时回调 ----
    export "DPI-C" task sv_report_mismatch;
    task sv_report_mismatch(input int out_idx,
                            input int exp_id,
                            input int exp_data,
                            input int got_data);
        begin
            $display("[SB-CALLBACK] MISMATCH output#%0d expected txn#%0d data=0x%08x got data=0x%08x",
                     out_idx, exp_id, exp_data, got_data);
        end
    endtask

    logic        rst_n = 1'b0;
    logic        wr_en;
    logic [31:0] wr_data;
    logic        full;
    logic        rd_en;
    logic [31:0] rd_data;
    logic        valid;

    sync_fifo #(.WIDTH(32), .DEPTH(16)) dut (
        .clk(clk), .rst_n(rst_n),
        .wr_en(wr_en), .wr_data(wr_data), .full(full),
        .rd_en(rd_en), .rd_data(rd_data), .valid(valid)
    );

    int unsigned rng_state;
    int          seed;
    int          rst_cnt;
    int          pushed;
    int          checked;
    int          r;
    int          rc;
    logic        reported;

    // xorshift32：周期 2^32-1，纯 SV 函数，不依赖仿真器随机数设施
    function automatic int unsigned next_rand;
        int unsigned x;
        x = rng_state;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        rng_state = x;
        return x;
    endfunction

    // 零时刻初始化：plusarg 播种、参考模型复位
    initial begin
        if (!$value$plusargs("SEED=%d", seed)) seed = 20261202;
        rng_state = $unsigned(seed);
        if (rng_state == 0) rng_state = 32'hdead_beef;
        $display("[TB] start, N_TXN=%0d SEED=%0d", N_TXN, seed);
        wr_en     = 1'b0;
        rd_en     = 1'b0;
        wr_data   = '0;
        pushed    = 0;
        checked   = 0;
        rst_cnt   = 0;
        reported  = 1'b0;
        tb_status = 0;
        ref_reset();
    end

    // 复位：前 4 个 negedge 保持低电平
    always @(negedge clk) begin
        if (rst_cnt < 4) begin
            rst_cnt = rst_cnt + 1;
            rst_n   = 1'b0;
        end else begin
            rst_n = 1'b1;
        end
    end

    // ---- 写驱动（negedge 阻塞驱动）：满则停，随机背压 ----
    always @(negedge clk) begin
        if (rst_n && pushed < N_TXN) begin
            r = next_rand() % 4;
            if (!full && r != 0) begin
                wr_data = next_rand();
                wr_en   = 1'b1;
                // 入队参考模型与 DUT 在同一拍，保证顺序基准一致
                ref_push(pushed, wr_data);
                pushed = pushed + 1;
            end else begin
                wr_en = 1'b0;
            end
        end else begin
            wr_en = 1'b0;
        end
    end

    // ---- 读请求（negedge 驱动，下一个 posedge 被 DUT 采样）----
    always @(negedge clk) begin
        if (rst_n && checked < N_TXN) begin
            if (valid && ((next_rand() % 5) != 0)) rd_en = 1'b1;
            else rd_en = 1'b0;
        end else begin
            rd_en = 1'b0;
        end
    end

    // ---- 输出比对与结束对账（posedge 采样）----
    always @(posedge clk) begin
        if (rst_n && rd_en && valid && checked < N_TXN) begin
            rc      = ref_check(checked, rd_data);
            checked = checked + 1;
        end
        if (rst_n && checked == N_TXN && !reported) begin
            reported = 1'b1;
            $display("[TB] all %0d transactions pushed, %0d checked", pushed, checked);
            $display("[TB] drain check: remaining=%0d checked=%0d errors=%0d checksum=0x%016x",
                     ref_remaining(), checked, ref_error_count(), ref_checksum());
            if (ref_remaining() != 0 || checked != N_TXN || ref_error_count() != 0) begin
                $display("[TB] SCOREBOARD FAIL");
                tb_status = 1;
            end else begin
                $display("[TB] SCOREBOARD PASS: %0d transactions matched in order", N_TXN);
                tb_status = 0;
            end
            $finish;
        end
    end
endmodule
