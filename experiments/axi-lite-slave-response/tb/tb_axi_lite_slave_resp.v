`timescale 1ns/1ps
// tb_axi_lite_slave_resp.v —— AXI-Lite 从机响应生成模块的自校验测试台
//
// 结构：
//   1) 记分板（always @(posedge clk)，读边沿到来的旧值）：
//      - 独立参考模型：按协议文字重写译码规则与 16 个读写寄存器镜像；
//      - 逐拍断言：BVALID/RVALID 时机、BRESP/RRESP、RDATA、反压期负载保持、非法响应码；
//      - 免费统计：握手次数、BRESP/RRESP 分布、反压拍数、先到通道分类。
//   2) 激励（initial）：定向场景 → 零 READY 反压 → 背靠背 → 3000 拍随机 → 阴性对照。
//   3) 结尾输出 RESULT=PASS/FAIL、checks、fails。
//
// 所有检查都是运行期真实计数，不改写、不预设。
module tb_axi_lite_slave_resp;

    localparam [1:0] OKAY   = 2'b00;
    localparam [1:0] SLVERR = 2'b10;
    localparam [1:0] DECERR = 2'b11;

    localparam integer RAND_CYCLES = 3000;

    // ---------------- 时钟与复位 ----------------
    reg clk;
    initial clk = 1'b0;
    always #5 clk = ~clk;

    reg rst_n;

    // ---------------- 主 DUT 信号 ----------------
    reg  [11:0] awaddr;
    reg         awvalid;
    wire        awready;

    reg  [31:0] wdata;
    reg  [3:0]  wstrb;
    reg         wlast;
    reg         wvalid;
    wire        wready;

    wire [1:0]  bresp;
    wire        bvalid;
    reg         bready;

    reg  [11:0] araddr;
    reg         arvalid;
    wire        arready;

    wire [31:0] rdata;
    wire [1:0]  rresp;
    wire        rvalid;
    reg         rready;

    axi_lite_slave_resp #(.ADDR_W(12)) dut (
        .clk     (clk),
        .rst_n   (rst_n),
        .awaddr  (awaddr),
        .awvalid (awvalid),
        .awready (awready),
        .wdata   (wdata),
        .wstrb   (wstrb),
        .wlast   (wlast),
        .wvalid  (wvalid),
        .wready  (wready),
        .bresp   (bresp),
        .bvalid  (bvalid),
        .bready  (bready),
        .araddr  (araddr),
        .arvalid (arvalid),
        .arready (arready),
        .rdata   (rdata),
        .rresp   (rresp),
        .rvalid  (rvalid),
        .rready  (rready)
    );

    // ---------------- 阴性对照（共享同一组主激励） ----------------
    wire        m_awready;
    wire        m_wready;
    wire [1:0]  m_bresp;
    wire        m_bvalid;
    wire        m_arready;
    wire [31:0] m_rdata;
    wire [1:0]  m_rresp;
    wire        m_rvalid;

    bad_resp_early_b mut (
        .clk     (clk),
        .rst_n   (rst_n),
        .awaddr  (awaddr),
        .awvalid (awvalid),
        .awready (m_awready),
        .wdata   (wdata),
        .wstrb   (wstrb),
        .wlast   (wlast),
        .wvalid  (wvalid),
        .wready  (m_wready),
        .bresp   (m_bresp),
        .bvalid  (m_bvalid),
        .bready  (bready),
        .araddr  (araddr),
        .arvalid (arvalid),
        .arready (m_arready),
        .rdata   (m_rdata),
        .rresp   (m_rresp),
        .rvalid  (m_rvalid),
        .rready  (rready)
    );

    // ---------------- 握手观测 ----------------
    wire aw_hs = awvalid & awready;
    wire w_hs  = wvalid  & wready;
    wire b_hs  = bvalid  & bready;
    wire ar_hs = arvalid & arready;
    wire r_hs  = rvalid  & rready;

    // 上一上升沿的握手结果（激励在下一 negedge 读取）
    reg aw_hs_m, w_hs_m, b_hs_m, ar_hs_m, r_hs_m;

    // ---------------- 计数 ----------------
    integer checks;
    integer fails;
    integer sim_cycles;

    task chk1;
        input            cond;
        input [8*128-1:0] tag;
        begin
            checks = checks + 1;
            if (!cond) begin
                fails = fails + 1;
                if (fails <= 25)
                    $display("FAIL #%0d @%0t %0s | awv=%b awr=%b wv=%b wr=%b bv=%b br=%b bresp=%b arv=%b arr=%b rv=%b rr=%b rresp=%b",
                             fails, $time, tag,
                             awvalid, awready, wvalid, wready, bvalid, bready, bresp,
                             arvalid, arready, rvalid, rready, rresp);
            end
        end
    endtask

    // ---------------- 参考模型状态 ----------------
    reg [31:0] ref_rw [0:15];

    reg        tb_aw_seen;
    reg [11:0] tb_aw_addr;
    reg        tb_w_seen;
    reg [31:0] tb_w_data;
    reg [3:0]  tb_w_strb;
    reg        tb_w_last;

    reg        tb_wr_pending;
    reg [1:0]  tb_wr_exp_bresp;
    reg        wr_complete_d;      // 上一沿完成双握手 -> 本沿必须看到 BVALID

    reg        tb_rd_pending;
    reg [1:0]  tb_rd_exp_rresp;
    reg [31:0] tb_rd_exp_rdata;
    reg        rd_complete_d;      // 上一沿 AR 握手 -> 本沿必须看到 RVALID

    reg        b_held, r_held;
    reg [1:0]  bresp_prev, rresp_prev;
    reg [31:0] rdata_prev;

    // ---------------- 统计 ----------------
    integer st_wr, st_b, st_rd, st_r;
    integer b_okay, b_slverr, b_decerr;
    integer r_okay, r_slverr, r_decerr;
    integer b_stall_cycles, b_stall_run, b_stall_max;
    integer r_stall_cycles, r_stall_run, r_stall_max;
    integer wr_aw_first, wr_w_first, wr_same;

    // ---------------- 参考模型：按协议文字重写的译码 ----------------
    function [1:0] ref_resp;
        input [11:0] addr;
        input        is_write;
        input        last_ok;
        begin
            if (addr[1:0] != 2'b00)       ref_resp = SLVERR;   // 未对齐
            else if (!last_ok)            ref_resp = SLVERR;   // WLAST 未置位
            else if (addr[11:6] == 6'd0)  ref_resp = OKAY;     // 0x000-0x03F 读写寄存器
            else if (addr[11:6] == 6'd1)  ref_resp = is_write ? SLVERR : OKAY; // 只读
            else                          ref_resp = DECERR;   // 未映射空洞
        end
    endfunction

    // ---------------- 记分板 / 逐拍断言（在上升沿读旧值） ----------------
    reg [11:0] eff_a;
    reg [31:0] eff_d;
    reg [3:0]  eff_s;
    reg        eff_l;
    reg        aw_seen_o, w_seen_o, complete_now;
    reg [1:0]  exp_b;
    integer    ii, bi, n;

    always @(posedge clk) begin
        aw_hs_m = 1'b0;
        w_hs_m  = 1'b0;
        b_hs_m  = 1'b0;
        ar_hs_m = 1'b0;
        r_hs_m  = 1'b0;
        if (!rst_n) begin
            tb_aw_seen    = 1'b0;
            tb_w_seen     = 1'b0;
            tb_wr_pending = 1'b0;
            wr_complete_d = 1'b0;
            tb_rd_pending = 1'b0;
            rd_complete_d = 1'b0;
            b_held        = 1'b0;
            r_held        = 1'b0;
            for (ii = 0; ii < 16; ii = ii + 1)
                ref_rw[ii] = 32'h0;
        end else begin
            sim_cycles = sim_cycles + 1;
            aw_hs_m = aw_hs;
            w_hs_m  = w_hs;
            b_hs_m  = b_hs;
            ar_hs_m = ar_hs;
            r_hs_m  = r_hs;

            // ===== 每拍必查：响应的时机、取值与反压保持 =====
            chk1(bvalid === (wr_complete_d | b_held),
                 "BVALID 恰在双握手完成后的下一拍拉高，并在反压期保持");
            chk1(rvalid === (rd_complete_d | r_held),
                 "RVALID 恰在 AR 握手后的下一拍拉高，并在反压期保持");
            if (bvalid) begin
                chk1(bresp === tb_wr_exp_bresp, "BRESP 与参考模型一致");
                chk1(tb_wr_pending === 1'b1,    "BVALID 时必有待回写事务");
            end
            if (rvalid) begin
                chk1(rresp === tb_rd_exp_rresp, "RRESP 与参考模型一致");
                chk1(rdata === tb_rd_exp_rdata, "RDATA 与参考模型一致");
                chk1(tb_rd_pending === 1'b1,    "RVALID 时必有待回读事务");
            end
            if (b_held)
                chk1(bvalid === 1'b1 && bresp === bresp_prev,
                     "B 反压期：BVALID 与 BRESP 必须保持");
            if (r_held)
                chk1(rvalid === 1'b1 && rresp === rresp_prev && rdata === rdata_prev,
                     "R 反压期：RVALID/RRESP/RDATA 必须保持");

            // ===== 读通道：先按写提交之前的镜像算期望（与 DUT 同沿读旧值一致） =====
            if (ar_hs) begin
                if (tb_rd_pending) chk1(1'b0, "上一笔读未完成不得再收 AR");
                tb_rd_exp_rresp = ref_resp(araddr, 1'b0, 1'b1);
                if (tb_rd_exp_rresp == OKAY) begin
                    if (araddr[11:6] == 6'd1)
                        tb_rd_exp_rdata = 32'hA5A50000 | {28'h0, araddr[5:2]};
                    else
                        tb_rd_exp_rdata = ref_rw[araddr[5:2]];
                end else begin
                    tb_rd_exp_rdata = 32'h0;
                end
                tb_rd_pending = 1'b1;
                st_rd = st_rd + 1;
            end

            if (r_hs) begin
                tb_rd_pending = 1'b0;
                st_r = st_r + 1;
                case (rresp)
                    OKAY:   r_okay   = r_okay + 1;
                    SLVERR: r_slverr = r_slverr + 1;
                    DECERR: r_decerr = r_decerr + 1;
                    default: chk1(1'b0, "RRESP 出现 AXI-Lite 不允许的编码");
                endcase
            end
            rd_complete_d = ar_hs;

            // ===== 写通道：先记 B 握手，再判定本沿是否完成一笔写 =====
            if (b_hs) begin
                if (tb_wr_pending !== 1'b1) chk1(1'b0, "B 握手时没有待回写事务");
                tb_wr_pending = 1'b0;
                st_b = st_b + 1;
                case (bresp)
                    OKAY:   b_okay   = b_okay + 1;
                    SLVERR: b_slverr = b_slverr + 1;
                    DECERR: b_decerr = b_decerr + 1;
                    default: chk1(1'b0, "BRESP 出现 AXI-Lite 不允许的编码");
                endcase
            end

            if (aw_hs && tb_aw_seen) chk1(1'b0, "AW 已缓存时不得再收第二个 AW");
            if (w_hs  && tb_w_seen)  chk1(1'b0, "W 已缓存时不得再收第二个 W");

            aw_seen_o = tb_aw_seen;
            w_seen_o  = tb_w_seen;
            eff_a = aw_seen_o ? tb_aw_addr : awaddr;
            eff_d = w_seen_o  ? tb_w_data  : wdata;
            eff_s = w_seen_o  ? tb_w_strb  : wstrb;
            eff_l = w_seen_o  ? tb_w_last  : wlast;

            complete_now = (aw_seen_o | aw_hs) & (w_seen_o | w_hs);
            if (complete_now && (tb_wr_pending || b_hs))
                chk1(1'b0, "上一笔写响应未结束不得开始新写");

            if (complete_now) begin
                exp_b = ref_resp(eff_a, 1'b1, eff_l);
                tb_wr_exp_bresp = exp_b;
                tb_wr_pending   = 1'b1;
                tb_aw_seen      = 1'b0;
                tb_w_seen       = 1'b0;
                st_wr = st_wr + 1;
                if (aw_seen_o && !w_seen_o)      wr_aw_first = wr_aw_first + 1;
                else if (w_seen_o && !aw_seen_o) wr_w_first  = wr_w_first + 1;
                else                             wr_same     = wr_same + 1;
                if (exp_b == OKAY) begin
                    for (bi = 0; bi < 4; bi = bi + 1)
                        if (eff_s[bi])
                            ref_rw[eff_a[5:2]][8*bi +: 8] = eff_d[8*bi +: 8];
                end
            end else begin
                if (aw_hs) begin
                    tb_aw_seen = 1'b1;
                    tb_aw_addr = awaddr;
                end
                if (w_hs) begin
                    tb_w_seen = 1'b1;
                    tb_w_data = wdata;
                    tb_w_strb = wstrb;
                    tb_w_last = wlast;
                end
            end
            wr_complete_d = complete_now;

            // ===== 反压统计 =====
            if (bvalid && !bready) begin
                b_stall_cycles = b_stall_cycles + 1;
                b_stall_run    = b_stall_run + 1;
                if (b_stall_run > b_stall_max) b_stall_max = b_stall_run;
            end else begin
                b_stall_run = 0;
            end
            if (rvalid && !rready) begin
                r_stall_cycles = r_stall_cycles + 1;
                r_stall_run    = r_stall_run + 1;
                if (r_stall_run > r_stall_max) r_stall_max = r_stall_run;
            end else begin
                r_stall_run = 0;
            end

            // ===== 为下一沿保存“本沿被反压”的负载 =====
            b_held     = bvalid && !bready;
            r_held     = rvalid && !rready;
            bresp_prev = bresp;
            rresp_prev = rresp;
            rdata_prev = rdata;
        end
    end

    // ---------------- 激励辅助 ----------------
    // 约定：调用 step 时激励已按“下一上升沿”设好；返回时停在 negedge。
    task step;
    begin
        @(posedge clk);
        #1;
        @(negedge clk);
    end
    endtask

    task idle_inputs;
    begin
        awvalid = 1'b0;
        wvalid  = 1'b0;
        arvalid = 1'b0;
        bready  = 1'b1;
        rready  = 1'b1;
        wlast   = 1'b1;
        wstrb   = 4'hF;
    end
    endtask

    // 随机地址：读写区 / 只读区 / 未映射空洞 / 未对齐 四类混合
    integer seed;
    function [11:0] rand_addr;
        input integer dummy;
        integer r;
        integer kind;
        reg [5:0] pg;
        reg [3:0] idx;
        reg [1:0] off;
        begin
            r = $random(seed);
            kind = (r & 32'h7FFFFFFF) % 100;
            idx  = (r >> 8) & 4'hF;
            off  = (r[13:12] == 2'b00) ? 2'b01 : r[13:12];
            if (kind < 45) begin
                pg = 6'd0;
                rand_addr = {pg, idx, 2'b00};
            end else if (kind < 60) begin
                pg = 6'd1;
                rand_addr = {pg, idx, 2'b00};
            end else if (kind < 75) begin
                pg = 6'd2 + ((r >> 16) & 6'd61);
                rand_addr = {pg, idx, 2'b00};
            end else begin
                if (kind < 88)      pg = 6'd0;
                else if (kind < 92) pg = 6'd1;
                else                pg = 6'd2 + ((r >> 16) & 6'd61);
                rand_addr = {pg, idx, off};
            end
        end
    endfunction

    // ---------------- 相位快照 ----------------
    integer chk0, fail0, cyc0;
    integer wr0, b0, rd0, r0;
    integer bo0, bs0, bd0, ro0, rs0, rd2_0;
    integer bst0, bmx0, rst0, rmx0, awf0, wf0, sm0;

    // ---------------- 激励主流程 ----------------
    integer i;
    integer b_stall_left, r_stall_left;
    integer aw_write_n, mag;
    reg [11:0] rndtmp;

    initial begin
        checks = 0;
        fails  = 0;
        sim_cycles = 0;
        st_wr = 0; st_b = 0; st_rd = 0; st_r = 0;
        b_okay = 0; b_slverr = 0; b_decerr = 0;
        r_okay = 0; r_slverr = 0; r_decerr = 0;
        b_stall_cycles = 0; b_stall_run = 0; b_stall_max = 0;
        r_stall_cycles = 0; r_stall_run = 0; r_stall_max = 0;
        wr_aw_first = 0; wr_w_first = 0; wr_same = 0;

        // 初始激励
        rst_n   = 1'b0;
        awaddr  = 12'h0;
        awvalid = 1'b0;
        wdata   = 32'h0;
        wstrb   = 4'hF;
        wlast   = 1'b1;
        wvalid  = 1'b0;
        bready  = 1'b1;
        araddr  = 12'h0;
        arvalid = 1'b0;
        rready  = 1'b1;

        repeat (3) @(negedge clk);
        rst_n = 1'b1;

        // ================= 相位 1：directed_aw_first =================
        chk0 = checks; fail0 = fails; cyc0 = sim_cycles;
        idle_inputs;
        step;                                        // 复位后第一个空拍：写侧全空闲
        chk1(bvalid === 1'b0 && rvalid === 1'b0, "复位后 BVALID/RVALID 均为 0");
        chk1(awready === 1'b1 && wready === 1'b1 && arready === 1'b1, "复位后三个 READY 就绪");

        // AW 先到：addr=0x000
        awvalid = 1'b1; awaddr = 12'h000; bready = 1'b1;
        step;
        awvalid = 1'b0;
        chk1(awready === 1'b0, "AW 已缓存 -> awready 拉低");
        chk1(wready  === 1'b1, "等待 W 时 wready 仍为 1");
        chk1(bvalid  === 1'b0, "只握手 AW 时不得提前给 B");

        step; chk1(bvalid === 1'b0, "AW 已握手、W 未到：BVALID 保持 0（空拍 1）");
        step; chk1(bvalid === 1'b0, "AW 已握手、W 未到：BVALID 保持 0（空拍 2）");
        step; chk1(bvalid === 1'b0, "AW 已握手、W 未到：BVALID 保持 0（空拍 3）");

        // W 迟到 3 拍
        wvalid = 1'b1; wdata = 32'h11223344; wstrb = 4'hF; wlast = 1'b1;
        step;                                        // 该沿 W 握手 -> 下一拍 BVALID
        wvalid = 1'b0;
        chk1(bvalid === 1'b1, "W 握手后的下一拍 BVALID 拉高");
        chk1(bresp === OKAY,  "0x000 写返回 OKAY");
        chk1(awready === 1'b0 && wready === 1'b0, "BVALID 期间写侧 READY 均为 0");
        step;                                        // bready=1 -> B 握手
        chk1(bvalid === 1'b0, "B 握手后 BVALID 清除");

        // 读回 0x000
        arvalid = 1'b1; araddr = 12'h000; rready = 1'b1;
        step;
        arvalid = 1'b0;
        chk1(rvalid === 1'b1 && rresp === OKAY && rdata === 32'h11223344,
             "读回 0x000 得到 0x11223344（OKAY）");
        chk1(arready === 1'b0, "RVALID 期间 arready 为 0");
        step;
        chk1(rvalid === 1'b0, "R 握手后 RVALID 清除");
        $display("PHASE directed_aw_first: cycles=%0d checks=%0d fails=%0d",
                 sim_cycles - cyc0, checks - chk0, fails - fail0);

        // ================= 相位 2：directed_w_first =================
        chk0 = checks; fail0 = fails; cyc0 = sim_cycles;

        // 同拍 AW+W 写满 0x008
        awvalid = 1'b1; awaddr = 12'h008;
        wvalid  = 1'b1; wdata = 32'hAABBCCDD; wstrb = 4'hF; wlast = 1'b1;
        bready  = 1'b1;
        step;
        awvalid = 1'b0; wvalid = 1'b0;
        chk1(bvalid === 1'b1 && bresp === OKAY, "同拍 AW+W -> 下一拍 BVALID=OKAY");
        step;
        chk1(bvalid === 1'b0, "同拍写：B 握手后清除");

        // W 先到，AW 晚 2 拍；WSTRB=0011 只改低两字节
        wvalid = 1'b1; wdata = 32'h55667788; wstrb = 4'b0011; wlast = 1'b1;
        step;
        wvalid = 1'b0;
        chk1(wready  === 1'b0, "W 已缓存 -> wready 拉低");
        chk1(awready === 1'b1, "只缓存 W 时 awready 仍为 1");
        chk1(bvalid  === 1'b0, "只握手 W 时不得提前给 B");
        step; chk1(bvalid === 1'b0, "W 已握手、AW 未到：BVALID 保持 0（空拍 1）");
        step; chk1(bvalid === 1'b0, "W 已握手、AW 未到：BVALID 保持 0（空拍 2）");

        awvalid = 1'b1; awaddr = 12'h008;
        step;
        awvalid = 1'b0;
        chk1(bvalid === 1'b1 && bresp === OKAY, "AW 握手补齐 -> 下一拍 BVALID=OKAY");
        step;
        chk1(bvalid === 1'b0, "B 握手后清除");

        arvalid = 1'b1; araddr = 12'h008;
        step;
        arvalid = 1'b0;
        chk1(rvalid === 1'b1 && rresp === OKAY && rdata === 32'hAABB7788,
             "WSTRB=0011 只改低两字节：0x008 读回 0xAABB7788");
        step;
        chk1(rvalid === 1'b0, "R 握手后清除");
        $display("PHASE directed_w_first: cycles=%0d checks=%0d fails=%0d",
                 sim_cycles - cyc0, checks - chk0, fails - fail0);

        // ================= 相位 3：directed_wlast0 =================
        chk0 = checks; fail0 = fails; cyc0 = sim_cycles;

        awvalid = 1'b1; awaddr = 12'h010;
        wvalid  = 1'b1; wdata = 32'hDEADBEEF; wstrb = 4'hF; wlast = 1'b0;
        step;
        awvalid = 1'b0; wvalid = 1'b0; wlast = 1'b1;
        chk1(bvalid === 1'b1 && bresp === SLVERR, "WLAST=0 的单拍写 -> BRESP=SLVERR");
        step;
        chk1(bvalid === 1'b0, "WLAST=0 写：B 握手后清除");

        arvalid = 1'b1; araddr = 12'h010;
        step;
        arvalid = 1'b0;
        chk1(rvalid === 1'b1 && rresp === OKAY && rdata === 32'h00000000,
             "WLAST=0 的写未落盘：0x010 仍为 0");
        step;
        chk1(rvalid === 1'b0, "R 握手后清除");
        $display("PHASE directed_wlast0: cycles=%0d checks=%0d fails=%0d",
                 sim_cycles - cyc0, checks - chk0, fails - fail0);

        // ================= 相位 4：directed_misaligned =================
        chk0 = checks; fail0 = fails; cyc0 = sim_cycles;

        // 未对齐写 0x002（0x000 的低 2 位非零）
        awvalid = 1'b1; awaddr = 12'h002;
        wvalid  = 1'b1; wdata = 32'hBAD0BEEF; wstrb = 4'hF; wlast = 1'b1;
        step;
        awvalid = 1'b0; wvalid = 1'b0;
        chk1(bvalid === 1'b1 && bresp === SLVERR, "未对齐写 0x002 -> BRESP=SLVERR");
        step;
        chk1(bvalid === 1'b0, "未对齐写：B 握手后清除");

        arvalid = 1'b1; araddr = 12'h000;
        step;
        arvalid = 1'b0;
        chk1(rvalid === 1'b1 && rresp === OKAY && rdata === 32'h11223344,
             "未对齐写不落盘：0x000 仍为 0x11223344");
        step;

        arvalid = 1'b1; araddr = 12'h001; rready = 1'b1;
        step;
        arvalid = 1'b0;
        chk1(rvalid === 1'b1 && rresp === SLVERR && rdata === 32'h0,
             "未对齐读 0x001 -> RRESP=SLVERR、RDATA=0");
        step;

        arvalid = 1'b1; araddr = 12'h046;
        step;
        arvalid = 1'b0;
        chk1(rvalid === 1'b1 && rresp === SLVERR && rdata === 32'h0,
             "只读区未对齐读 0x046 -> SLVERR（未对齐优先）");
        step;

        awvalid = 1'b1; awaddr = 12'h041;
        wvalid  = 1'b1; wdata = 32'h12345678; wstrb = 4'hF; wlast = 1'b1;
        step;
        awvalid = 1'b0; wvalid = 1'b0;
        chk1(bvalid === 1'b1 && bresp === SLVERR, "只读区未对齐写 0x041 -> SLVERR");
        step;
        chk1(bvalid === 1'b0, "B 握手后清除");
        $display("PHASE directed_misaligned: cycles=%0d checks=%0d fails=%0d",
                 sim_cycles - cyc0, checks - chk0, fails - fail0);

        // ================= 相位 5：directed_ro =================
        chk0 = checks; fail0 = fails; cyc0 = sim_cycles;

        arvalid = 1'b1; araddr = 12'h044;
        step;
        arvalid = 1'b0;
        chk1(rvalid === 1'b1 && rresp === OKAY && rdata === 32'hA5A50001,
             "只读寄存器 0x044 读回 0xA5A50001（OKAY）");
        step;
        chk1(rvalid === 1'b0, "R 握手后清除");

        awvalid = 1'b1; awaddr = 12'h044;
        wvalid  = 1'b1; wdata = 32'h12345678; wstrb = 4'hF; wlast = 1'b1;
        step;
        awvalid = 1'b0; wvalid = 1'b0;
        chk1(bvalid === 1'b1 && bresp === SLVERR, "写只读寄存器 0x044 -> BRESP=SLVERR");
        step;
        chk1(bvalid === 1'b0, "B 握手后清除");

        arvalid = 1'b1; araddr = 12'h044;
        step;
        arvalid = 1'b0;
        chk1(rvalid === 1'b1 && rresp === OKAY && rdata === 32'hA5A50001,
             "只读寄存器写入被拒后值不变");
        step;

        arvalid = 1'b1; araddr = 12'h07C;
        step;
        arvalid = 1'b0;
        chk1(rvalid === 1'b1 && rresp === OKAY && rdata === 32'hA5A5000F,
             "只读区末位 0x07C 读回 0xA5A5000F");
        step;
        $display("PHASE directed_ro: cycles=%0d checks=%0d fails=%0d",
                 sim_cycles - cyc0, checks - chk0, fails - fail0);

        // ================= 相位 6：directed_unmapped =================
        chk0 = checks; fail0 = fails; cyc0 = sim_cycles;

        arvalid = 1'b1; araddr = 12'h080;
        step;
        arvalid = 1'b0;
        chk1(rvalid === 1'b1 && rresp === DECERR && rdata === 32'h0,
             "未映射读 0x080 -> RRESP=DECERR、RDATA=0");
        step;

        awvalid = 1'b1; awaddr = 12'h080;
        wvalid  = 1'b1; wdata = 32'h0BADF00D; wstrb = 4'hF; wlast = 1'b1;
        step;
        awvalid = 1'b0; wvalid = 1'b0;
        chk1(bvalid === 1'b1 && bresp === DECERR, "未映射写 0x080 -> BRESP=DECERR");
        step;
        chk1(bvalid === 1'b0, "B 握手后清除");

        arvalid = 1'b1; araddr = 12'hFFC;
        step;
        arvalid = 1'b0;
        chk1(rvalid === 1'b1 && rresp === DECERR && rdata === 32'h0,
             "窗口末端 0xFFC 读 -> DECERR");
        step;

        awvalid = 1'b1; awaddr = 12'hFFC;
        wvalid  = 1'b1; wdata = 32'h0000BEEF; wstrb = 4'hF; wlast = 1'b1;
        step;
        awvalid = 1'b0; wvalid = 1'b0;
        chk1(bvalid === 1'b1 && bresp === DECERR, "窗口末端 0xFFC 写 -> DECERR");
        step;
        chk1(bvalid === 1'b0, "B 握手后清除");
        $display("PHASE directed_unmapped: cycles=%0d checks=%0d fails=%0d",
                 sim_cycles - cyc0, checks - chk0, fails - fail0);

        // ================= 相位 7：directed_zero_ready =================
        chk0 = checks; fail0 = fails; cyc0 = sim_cycles;

        // 7.1 BREADY 一直为 0：写完成后的下一拍 BVALID 必须自己拉高并保持
        awvalid = 1'b1; awaddr = 12'h010;
        wvalid  = 1'b1; wdata = 32'hCAFEF00D; wstrb = 4'hF; wlast = 1'b1;
        bready  = 1'b0;
        rready  = 1'b1;
        step;
        awvalid = 1'b0; wvalid = 1'b0;
        chk1(bvalid === 1'b1 && bresp === OKAY, "BREADY=0 时 BVALID 仍按时拉高（VALID 不依赖 READY）");
        for (i = 0; i < 5; i = i + 1) begin
            step;
            chk1(bvalid === 1'b1 && bresp === OKAY, "BREADY=0 持续 6 拍：BVALID/BRESP 保持");
        end
        // B 通道被反压期间，读通道仍可独立完成（读 0x010）
        arvalid = 1'b1; araddr = 12'h010;
        step;
        arvalid = 1'b0;
        chk1(bvalid === 1'b1, "B 反压期间写响应仍挂着");
        chk1(rvalid === 1'b1 && rresp === OKAY && rdata === 32'hCAFEF00D,
             "B 反压期间读通道仍能返回 0xCAFEF00D");
        bready = 1'b1;
        step;                                          // B 与 R 同沿握手
        chk1(bvalid === 1'b0 && rvalid === 1'b0, "BREADY/RREADY 释放后两通道同时收尾");

        // 7.2 RREADY 一直为 0：AR 握手后的下一拍 RVALID 必须自己拉高并保持
        arvalid = 1'b1; araddr = 12'h010; rready = 1'b0; bready = 1'b1;
        step;
        arvalid = 1'b0;
        chk1(rvalid === 1'b1 && rresp === OKAY && rdata === 32'hCAFEF00D,
             "RREADY=0 时 RVALID 仍按时拉高且数据正确");
        for (i = 0; i < 5; i = i + 1) begin
            step;
            chk1(rvalid === 1'b1 && rresp === OKAY && rdata === 32'hCAFEF00D,
                 "RREADY=0 持续 6 拍：RVALID/RRESP/RDATA 保持");
        end
        // R 反压期间，新 AR 不得被收（outstanding=1）
        arvalid = 1'b1; araddr = 12'h000;
        step;
        chk1(arready === 1'b0, "RVALID 未收尾时 arready 保持 0（不再收 AR）");
        arvalid = 1'b0;
        rready  = 1'b1;
        step;
        chk1(rvalid === 1'b0, "RREADY 释放后 RVALID 清除");
        $display("PHASE directed_zero_ready: cycles=%0d checks=%0d fails=%0d",
                 sim_cycles - cyc0, checks - chk0, fails - fail0);

        // ================= 相位 8：directed_back_to_back =================
        // 每 2 拍一笔写：沿 A 收 AW+W，沿 B 收 B；B 握手后的下一沿才能再收下一笔 AW/W
        chk0 = checks; fail0 = fails; cyc0 = sim_cycles;
        wr0 = st_wr; b0 = st_b;

        bready = 1'b1; rready = 1'b1;
        awvalid = 1'b1; awaddr = 12'h000;
        wvalid  = 1'b1; wdata = 32'h10000000; wstrb = 4'hF; wlast = 1'b1;
        step;                                          // 沿 A：第 0 笔握手
        chk1(bvalid === 1'b1 && bresp === OKAY, "背靠背写：完成后的下一拍 BVALID=OKAY");
        chk1(awready === 1'b0 && wready === 1'b0, "BVALID 期间不收下一笔 AW/W");
        awvalid = 1'b0; wvalid = 1'b0;
        for (i = 1; i < 16; i = i + 1) begin
            step;                                      // 沿 B：B 握手
            chk1(bvalid === 1'b0, "背靠背写：B 握手后 BVALID 清除");
            awvalid = 1'b1; awaddr = i * 4;
            wvalid  = 1'b1; wdata  = 32'h10000000 + i; wstrb = 4'hF; wlast = 1'b1;
            step;                                      // 沿 A：第 i 笔握手
            chk1(bvalid === 1'b1 && bresp === OKAY, "背靠背写：每一笔都在下一拍给 OKAY");
            chk1(awready === 1'b0 && wready === 1'b0, "BVALID 期间不收下一笔 AW/W");
            awvalid = 1'b0; wvalid = 1'b0;
        end
        step;                                          // 最后一笔的 B 握手
        chk1(bvalid === 1'b0, "最后一笔 B 握手后 BVALID 清除");
        chk1(st_wr - wr0 == 16, "背靠背 16 笔写全部完成（未丢未重）");
        chk1(st_b  - b0  == 16, "背靠背 16 个 B 响应全部握手");

        // 读回 16 个寄存器
        for (i = 0; i < 16; i = i + 1) begin
            arvalid = 1'b1; araddr = i * 4;
            step;
            arvalid = 1'b0;
            chk1(rvalid === 1'b1 && rresp === OKAY && rdata === (32'h10000000 + i),
                 "背靠背写后读回 16 个寄存器逐个一致");
            step;
        end
        $display("PHASE directed_back_to_back: cycles=%0d (16 笔写) checks=%0d fails=%0d",
                 sim_cycles - cyc0, checks - chk0, fails - fail0);

        // ================= 相位 9：random（随机反压 3000 拍） =================
        chk0 = checks; fail0 = fails; cyc0 = sim_cycles;
        wr0 = st_wr; b0 = st_b; rd0 = st_rd; r0 = st_r;
        bo0 = b_okay; bs0 = b_slverr; bd0 = b_decerr;
        ro0 = r_okay; rs0 = r_slverr; rd2_0 = r_decerr;
        bst0 = b_stall_cycles; bmx0 = b_stall_max;
        rst0 = r_stall_cycles; rmx0 = r_stall_max;
        awf0 = wr_aw_first; wf0 = wr_w_first; sm0 = wr_same;

        seed = 32'h2026_1228;
        b_stall_left = 0;
        r_stall_left = 0;
        awvalid = 1'b0; wvalid = 1'b0; arvalid = 1'b0;
        bready = 1'b1; rready = 1'b1; wlast = 1'b1; wstrb = 4'hF;

        for (i = 0; i < RAND_CYCLES; i = i + 1) begin
            // AW：VALID 一旦拉高，在 READY 未到前保持负载不变
            if (!awvalid || aw_hs_m) begin
                if ((($random(seed) & 32'h7FFFFFFF) % 100) < 55) begin
                    awvalid = 1'b1;
                    awaddr  = rand_addr(0);
                end else begin
                    awvalid = 1'b0;
                end
            end
            // W
            if (!wvalid || w_hs_m) begin
                if ((($random(seed) & 32'h7FFFFFFF) % 100) < 55) begin
                    wvalid = 1'b1;
                    wdata  = $random(seed);
                    wstrb  = $random(seed);
                    wlast  = ((($random(seed) & 32'h7FFFFFFF) % 100) < 92);
                end else begin
                    wvalid = 1'b0;
                end
            end
            // AR
            if (!arvalid || ar_hs_m) begin
                if ((($random(seed) & 32'h7FFFFFFF) % 100) < 40) begin
                    arvalid = 1'b1;
                    araddr  = rand_addr(0);
                end else begin
                    arvalid = 1'b0;
                end
            end
            // BREADY：随机反压段（连续 1~5 拍低电平）
            if (b_stall_left > 0) begin
                bready = 1'b0;
                b_stall_left = b_stall_left - 1;
            end else begin
                bready = 1'b1;
                if ((($random(seed) & 32'h7FFFFFFF) % 100) < 18) begin
                    bready = 1'b0;
                    b_stall_left = ($random(seed) & 32'h7FFFFFFF) % 5;
                end
            end
            // RREADY：同理
            if (r_stall_left > 0) begin
                rready = 1'b0;
                r_stall_left = r_stall_left - 1;
            end else begin
                rready = 1'b1;
                if ((($random(seed) & 32'h7FFFFFFF) % 100) < 18) begin
                    rready = 1'b0;
                    r_stall_left = ($random(seed) & 32'h7FFFFFFF) % 5;
                end
            end

            step;
        end

        // 排空：不再发新请求，把还挂着的 VALID 走到握手，等响应收尾
        bready = 1'b1; rready = 1'b1;
        for (i = 0; i < 60; i = i + 1) begin
            if (aw_hs_m) awvalid = 1'b0;
            if (w_hs_m)  wvalid  = 1'b0;
            if (ar_hs_m) arvalid = 1'b0;
            // 若只剩半笔写（只收了 AW 或只收了 W），补上另一半把事务收完
            if (tb_aw_seen && !wvalid && !w_hs_m) begin
                wvalid = 1'b1; wdata = 32'h0; wstrb = 4'hF; wlast = 1'b1;
            end
            if (tb_w_seen && !awvalid && !aw_hs_m) begin
                awvalid = 1'b1; awaddr = 12'h000;
            end
            if (!awvalid && !wvalid && !arvalid && !bvalid && !rvalid &&
                !tb_aw_seen && !tb_w_seen && !tb_wr_pending && !tb_rd_pending) begin
                i = 60;
            end else begin
                step;
            end
        end
        chk1(!awvalid && !wvalid && !arvalid && !bvalid && !rvalid &&
             !tb_aw_seen && !tb_w_seen, "随机激励排空后五通道回到空闲");
        chk1(st_wr - wr0 == st_b - b0, "随机阶段：写完成数 == B 握手数");
        chk1(st_rd - rd0 == st_r - r0, "随机阶段：AR 握手数 == R 握手数");

        $display("PHASE random: cycles=%0d writes=%0d reads=%0d checks=%0d fails=%0d",
                 sim_cycles - cyc0, st_wr - wr0, st_rd - rd0, checks - chk0, fails - fail0);
        $display("  BRESP b_okay=%0d b_slverr=%0d b_decerr=%0d | RRESP r_okay=%0d r_slverr=%0d r_decerr=%0d",
                 b_okay - bo0, b_slverr - bs0, b_decerr - bd0,
                 r_okay - ro0, r_slverr - rs0, r_decerr - rd2_0);
        $display("  STALL b_cycles=%0d b_max_run=%0d | r_cycles=%0d r_max_run=%0d",
                 b_stall_cycles - bst0, b_stall_max - bmx0,
                 r_stall_cycles - rst0, r_stall_max - rmx0);
        $display("  ARRIVAL aw_first=%0d w_first=%0d same_cycle=%0d",
                 wr_aw_first - awf0, wr_w_first - wf0, wr_same - sm0);

        // ================= 相位 10：mutant_early_b（阴性对照） =================
        chk0 = checks; fail0 = fails; cyc0 = sim_cycles;

        awvalid = 1'b0; wvalid = 1'b1; wdata = 32'hDEAD0001; wstrb = 4'hF; wlast = 1'b1;
        bready  = 1'b0; arvalid = 1'b0; rready = 1'b1;
        step;                                          // 沿 1：W 握手，AW 尚未到
        wvalid = 1'b0;
        chk1(bvalid === 1'b0,   "主 DUT：只握手 W 时不给 B（等 AW）");
        chk1(m_bvalid === 1'b1, "阴性对照：W 握手后就亮 BVALID（提前给 B）");
        step;                                          // 沿 2
        chk1(bvalid === 1'b0,   "主 DUT：等 AW 第 2 拍仍无 B");
        chk1(m_bvalid === 1'b1, "阴性对照：AW 未到 B 仍挂着（提前给 B 持续）");
        step;                                          // 沿 3
        chk1(bvalid === 1'b0,   "主 DUT：等 AW 第 3 拍仍无 B");

        awvalid = 1'b1; awaddr = 12'h080;              // 未映射地址，应 DECERR
        bready  = 1'b0;
        step;                                          // 沿 4：AW 补齐
        awvalid = 1'b0;
        chk1(bvalid === 1'b1 && bresp === DECERR,  "主 DUT：AW 补齐后给 B，0x080 -> DECERR");
        chk1(m_bvalid === 1'b1 && m_bresp === OKAY, "阴性对照：0x080 回 OKAY（BRESP 恒 OKAY）");

        bready = 1'b1;
        step;                                          // 沿 5：B 握手
        chk1(bvalid === 1'b0,   "主 DUT：B 握手后清除");
        chk1(m_bvalid === 1'b0, "阴性对照：B 握手后清除");
        $display("PHASE mutant_early_b: cycles=%0d checks=%0d fails=%0d flagged_early_b=1 flagged_wrong_bresp=1",
                 sim_cycles - cyc0, checks - chk0, fails - fail0);

        // ================= 汇总 =================
        $display("TOTAL writes=%0d writes_b=%0d reads=%0d reads_r=%0d",
                 st_wr, st_b, st_rd, st_r);
        $display("RESULT=%0s checks=%0d fails=%0d",
                 (fails == 0) ? "PASS" : "FAIL", checks, fails);
        $finish;
    end

endmodule
