`timescale 1ns/1ps
// tb_axi_lite_master_req.v —— AXI-Lite 主机发起模块自校验 TB
//
// 结构：主机 axi_lite_master_req -> fault_slave_wrap（故障注入）-> R047 从机 axi_lite_slave_resp。
// 参考模型：按 R047 的地址窗口文字重写 ref_resp()，16 个读写寄存器镜像 ref_regs[]。
// 每拍断言（记分板）：
//   busy / cmd_ready 关系；VALID 与负载在反压期保持；握手后不得重复拉 VALID；
//   同一时刻不得读写并发（outstanding = 1）；BREADY/RREADY 只在对应等待状态且受 resp_allow 控制；
//   AW/W/AR/B/R 握手合法性；resp_valid 单拍脉冲；resp_code / resp_rdata 与参考模型一致；
//   超时只在连续 TIMEOUT_CYCLES 拍没有 VALID 时发生，超时后不吃晚到的响应。
module tb_axi_lite_master_req;

    localparam ADDR_W         = 12;
    localparam TIMEOUT_CYCLES = 16;
    localparam REQ_DELAY      = 3;
    localparam RSP_DELAY      = 4;

    reg clk;
    reg rst_n;
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // 命令口
    reg         cmd_valid;
    reg         cmd_write;
    reg  [11:0] cmd_addr;
    reg  [31:0] cmd_wdata;
    reg  [3:0]  cmd_wstrb;
    wire        cmd_ready;
    reg         resp_allow;
    // 结果口
    wire        resp_valid;
    wire [1:0]  resp_code;
    wire [31:0] resp_rdata;
    wire        resp_timeout;
    wire        busy;
    // 主机 <-> 故障包装层
    wire [11:0] m_awaddr;
    wire        m_awvalid, m_awready;
    wire [31:0] m_wdata;
    wire [3:0]  m_wstrb;
    reg         m_wlast;
    wire        m_wvalid, m_wready;
    wire [1:0]  m_bresp;
    wire        m_bvalid, m_bready;
    wire [11:0] m_araddr;
    wire        m_arvalid, m_arready;
    wire [31:0] m_rdata;
    wire [1:0]  m_rresp;
    wire        m_rvalid, m_rready;
    reg  [1:0]  fault_mode;

    axi_lite_master_req #(
        .ADDR_W(ADDR_W),
        .TIMEOUT_CYCLES(TIMEOUT_CYCLES)
    ) u_dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .cmd_valid    (cmd_valid),
        .cmd_write    (cmd_write),
        .cmd_addr     (cmd_addr),
        .cmd_wdata    (cmd_wdata),
        .cmd_wstrb    (cmd_wstrb),
        .cmd_ready    (cmd_ready),
        .resp_allow   (resp_allow),
        .resp_valid   (resp_valid),
        .resp_code    (resp_code),
        .resp_rdata   (resp_rdata),
        .resp_timeout (resp_timeout),
        .busy         (busy),
        .m_awaddr     (m_awaddr),
        .m_awvalid    (m_awvalid),
        .m_awready    (m_awready),
        .m_wdata      (m_wdata),
        .m_wstrb      (m_wstrb),
        .m_wvalid     (m_wvalid),
        .m_wready     (m_wready),
        .m_bresp      (m_bresp),
        .m_bvalid     (m_bvalid),
        .m_bready     (m_bready),
        .m_araddr     (m_araddr),
        .m_arvalid    (m_arvalid),
        .m_arready    (m_arready),
        .m_rdata      (m_rdata),
        .m_rresp      (m_rresp),
        .m_rvalid     (m_rvalid),
        .m_rready     (m_rready)
    );

    fault_slave_wrap #(
        .ADDR_W(ADDR_W),
        .REQ_DELAY(REQ_DELAY),
        .RSP_DELAY(RSP_DELAY)
    ) u_slave (
        .clk        (clk),
        .rst_n      (rst_n),
        .fault_mode (fault_mode),
        .m_awaddr   (m_awaddr),
        .m_awvalid  (m_awvalid),
        .m_awready  (m_awready),
        .m_wdata    (m_wdata),
        .m_wstrb    (m_wstrb),
        .m_wlast    (m_wlast),
        .m_wvalid   (m_wvalid),
        .m_wready   (m_wready),
        .m_bresp    (m_bresp),
        .m_bvalid   (m_bvalid),
        .m_bready   (m_bready),
        .m_araddr   (m_araddr),
        .m_arvalid  (m_arvalid),
        .m_arready  (m_arready),
        .m_rdata    (m_rdata),
        .m_rresp    (m_rresp),
        .m_rvalid   (m_rvalid),
        .m_rready   (m_rready)
    );

    // ------------------------------------------------------------------
    // 记分板
    // ------------------------------------------------------------------
    integer checks, fails, cyc;
    reg        in_txn;
    reg        txn_wr;
    reg        txn_wlast;
    reg        txn_expect_to;
    reg [11:0] txn_addr;
    reg [31:0] txn_wdata;
    reg [3:0]  txn_wstrb;
    reg        aw_done, w_done, ar_done;
    integer    nocnt;
    reg [31:0] ref_regs [0:15];

    reg        p_awv, p_awr, p_wv, p_wr, p_arv, p_arr, p_respv;
    reg [11:0] p_awa, p_ara;
    reg [31:0] p_wd;
    reg [3:0]  p_ws;

    integer n_wr, n_rd, n_aw_hs, n_w_hs, n_b_hs, n_ar_hs, n_r_hs;
    integer n_okay, n_slverr, n_decerr, n_timeouts, n_idle_bvalid;

    integer k;
    integer r;

    task chk;
        input cond;
        input [8*64-1:0] msg;
        begin
            checks = checks + 1;
            if (cond !== 1'b1) begin
                fails = fails + 1;
                if (fails <= 40)
                    $display("FAIL @cyc=%0d: %0s", cyc, msg);
            end
        end
    endtask

    function [1:0] ref_resp;
        input [11:0] a;
        input        wr;
        input        last_ok;
        begin
            if (a[1:0] != 2'b00)      ref_resp = 2'b10;
            else if (!last_ok)        ref_resp = 2'b10;
            else if (a[11:6] == 6'd0) ref_resp = 2'b00;
            else if (a[11:6] == 6'd1) ref_resp = wr ? 2'b10 : 2'b00;
            else                      ref_resp = 2'b11;
        end
    endfunction

    reg [1:0]  exp_r;
    reg [31:0] exp_rd;

    always @(posedge clk) begin
        if (!rst_n) begin
            in_txn        <= 1'b0;
            txn_wr        <= 1'b0;
            txn_wlast     <= 1'b1;
            txn_expect_to <= 1'b0;
            txn_addr      <= 12'h000;
            txn_wdata     <= 32'h0;
            txn_wstrb     <= 4'h0;
            aw_done       <= 1'b0;
            w_done        <= 1'b0;
            ar_done       <= 1'b0;
            nocnt         <= 0;
            p_awv <= 1'b0; p_awr <= 1'b0; p_wv <= 1'b0; p_wr <= 1'b0;
            p_arv <= 1'b0; p_arr <= 1'b0; p_respv <= 1'b0;
            p_awa <= 12'h000; p_ara <= 12'h000; p_wd <= 32'h0; p_ws <= 4'h0;
            for (k = 0; k < 16; k = k + 1) ref_regs[k] <= 32'h0;
        end else begin
            cyc = cyc + 1;

            // --- 状态与接口纪律 ---
            chk(busy === (in_txn & ~resp_valid), "busy === in_txn & ~resp_valid");
            chk(cmd_ready === ~busy, "cmd_ready === ~busy");

            if (p_awv & ~p_awr) chk(m_awvalid && (m_awaddr === p_awa), "AWVALID/AWADDR held while AWREADY=0");
            if (p_wv  & ~p_wr)  chk(m_wvalid && (m_wdata === p_wd) && (m_wstrb === p_ws), "WVALID/WDATA/WSTRB held while WREADY=0");
            if (p_arv & ~p_arr) chk(m_arvalid && (m_araddr === p_ara), "ARVALID/ARADDR held while ARREADY=0");

            chk(!(m_arvalid && (m_awvalid || m_wvalid)), "no read request together with write request");
            if (aw_done) chk(!m_awvalid, "AWVALID stays low after AW handshake");
            if (w_done)  chk(!m_wvalid,  "WVALID stays low after W handshake");
            if (ar_done) chk(!m_arvalid, "ARVALID stays low after AR handshake");

            if (m_bready) chk(in_txn && txn_wr && aw_done && w_done && !resp_valid, "BREADY only while waiting for B");
            if (m_rready) chk(in_txn && !txn_wr && ar_done && !resp_valid, "RREADY only while waiting for R");
            chk(!(m_bready && m_rready), "BREADY and RREADY never high together");
            if (!resp_allow) chk(!m_bready && !m_rready, "ready low when resp_allow=0");
            if (!in_txn) begin
                chk(!m_bready && !m_rready, "no ready while idle");
                chk(!m_awvalid && !m_wvalid && !m_arvalid, "no request valid while idle");
                if (m_bvalid) n_idle_bvalid = n_idle_bvalid + 1;
            end

            if (m_awvalid && m_awready) chk(in_txn && txn_wr && !aw_done, "AW handshake legal");
            if (m_wvalid && m_wready)   chk(in_txn && txn_wr && !w_done, "W handshake legal");
            if (m_arvalid && m_arready) chk(in_txn && !txn_wr && !ar_done, "AR handshake legal");
            if (m_bvalid && m_bready)   chk(in_txn && txn_wr && aw_done && w_done, "B handshake legal");
            if (m_rvalid && m_rready)   chk(in_txn && !txn_wr && ar_done, "R handshake legal");

            // --- 超时计数：等响应状态且 VALID 未到的连续拍 ---
            if (in_txn && !resp_valid) begin
                if (txn_wr) begin
                    if (aw_done && w_done && !m_bvalid) nocnt <= nocnt + 1;
                end else begin
                    if (ar_done && !m_rvalid) nocnt <= nocnt + 1;
                end
                if (!txn_expect_to) chk(nocnt < TIMEOUT_CYCLES, "no timeout count without fault");
            end

            // --- 结果脉冲 ---
            if (resp_valid) begin
                chk(in_txn, "resp_valid only while a txn is outstanding");
                chk(!p_respv, "resp_valid is a single-cycle pulse");
                if (resp_timeout) begin
                    chk(txn_expect_to, "timeout only when response is dropped");
                    chk(nocnt == TIMEOUT_CYCLES, "timeout exactly after TIMEOUT_CYCLES blank cycles");
                    chk((resp_code === 2'b00) && (resp_rdata === 32'h0), "timeout result is clean");
                    chk(!m_bready && !m_rready, "no ready in timeout result cycle");
                    n_timeouts = n_timeouts + 1;
                end else begin
                    chk(!txn_expect_to, "response must not arrive when dropped");
                    if (txn_wr) begin
                        exp_r = ref_resp(txn_addr, 1'b1, txn_wlast);
                        chk(resp_code === exp_r, "BRESP matches reference");
                        chk(resp_rdata === 32'h0, "write result rdata is zero");
                        if (exp_r == 2'b00) begin
                            for (k = 0; k < 4; k = k + 1)
                                if (txn_wstrb[k])
                                    ref_regs[txn_addr[5:2]][8*k +: 8] <= txn_wdata[8*k +: 8];
                        end
                    end else begin
                        exp_r = ref_resp(txn_addr, 1'b0, 1'b1);
                        if (exp_r != 2'b00)      exp_rd = 32'h0;
                        else if (txn_addr[11:6] == 6'd1) exp_rd = {16'hA5A5, 12'h000, txn_addr[5:2]};
                        else                     exp_rd = ref_regs[txn_addr[5:2]];
                        chk(resp_code === exp_r, "RRESP matches reference");
                        chk(resp_rdata === exp_rd, "RDATA matches reference");
                    end
                    if (resp_code == 2'b00) n_okay = n_okay + 1;
                    else if (resp_code == 2'b10) n_slverr = n_slverr + 1;
                    else n_decerr = n_decerr + 1;
                end
                in_txn <= 1'b0;
            end

            // --- 命令握手 / 通道握手 ---
            if (cmd_valid && cmd_ready) begin
                in_txn        <= 1'b1;
                txn_wr        <= cmd_write;
                txn_addr      <= cmd_addr;
                txn_wdata     <= cmd_wdata;
                txn_wstrb     <= cmd_wstrb;
                txn_wlast     <= m_wlast;
                txn_expect_to <= (fault_mode == 2'd2) || (fault_mode == 2'd3);
                aw_done       <= 1'b0;
                w_done        <= 1'b0;
                ar_done       <= 1'b0;
                nocnt         <= 0;
                if (cmd_write) n_wr = n_wr + 1; else n_rd = n_rd + 1;
            end else begin
                if (m_awvalid && m_awready) begin aw_done <= 1'b1; n_aw_hs = n_aw_hs + 1; end
                if (m_wvalid  && m_wready)  begin w_done  <= 1'b1; n_w_hs  = n_w_hs  + 1; end
                if (m_arvalid && m_arready) begin ar_done <= 1'b1; n_ar_hs = n_ar_hs + 1; end
            end
            if (m_bvalid && m_bready) n_b_hs = n_b_hs + 1;
            if (m_rvalid && m_rready) n_r_hs = n_r_hs + 1;

            // --- 影子寄存器 ---
            p_awv <= m_awvalid; p_awr <= m_awready; p_awa <= m_awaddr;
            p_wv  <= m_wvalid;  p_wr  <= m_wready;  p_wd  <= m_wdata; p_ws <= m_wstrb;
            p_arv <= m_arvalid; p_arr <= m_arready; p_ara <= m_araddr;
            p_respv <= resp_valid;
        end
    end

    // ------------------------------------------------------------------
    // 驱动任务（都在 negedge 时刻进入 / 返回）
    // ------------------------------------------------------------------
    task reset_dut;
        begin
            rst_n = 1'b0;
            cmd_valid = 1'b0; cmd_write = 1'b0; cmd_addr = 12'h000;
            cmd_wdata = 32'h0; cmd_wstrb = 4'hF;
            resp_allow = 1'b1; fault_mode = 2'd0; m_wlast = 1'b1;
            repeat (4) @(negedge clk);   // 4 个下降沿之间 3 个上升沿，同步复位足量
            rst_n = 1'b1;                // 返回时停在下降沿，下一相位的第一个上升沿才计数
        end
    endtask

    task send_cmd;
        input        wr;
        input [11:0] addr;
        input [31:0] wdata;
        input [3:0]  wstrb;
        begin
            cmd_valid = 1'b1; cmd_write = wr; cmd_addr = addr;
            cmd_wdata = wdata; cmd_wstrb = wstrb;
            @(posedge clk);
            while (cmd_ready !== 1'b1) @(posedge clk);
            @(negedge clk);
            cmd_valid = 1'b0;
        end
    endtask

    task wait_resp;
        output [1:0]  code;
        output [31:0] rdat;
        output        to;
        integer guard;
        begin
            guard = 0;
            @(negedge clk);
            while ((resp_valid !== 1'b1) && (guard < 400)) begin
                guard = guard + 1;
                @(negedge clk);
            end
            code = resp_code; rdat = resp_rdata; to = resp_timeout;
        end
    endtask

    task wait_resp_rand_allow;
        output [1:0]  code;
        output [31:0] rdat;
        output        to;
        integer guard;
        integer rr;
        begin
            guard = 0;
            @(negedge clk);
            while ((resp_valid !== 1'b1) && (guard < 400)) begin
                guard = guard + 1;
                rr = $random & 32'h7fffffff;
                if ((rr % 8) < 2) resp_allow = 1'b0;
                else if ((rr % 8) < 5) resp_allow = 1'b1;
                @(negedge clk);
            end
            resp_allow = 1'b1;
            code = resp_code; rdat = resp_rdata; to = resp_timeout;
        end
    endtask

    // ------------------------------------------------------------------
    // 相位
    // ------------------------------------------------------------------
    reg [1:0]  rc;
    reg [31:0] rd;
    reg        rto;
    integer    c0, k0, f0, t0, lat;
    integer    n_rand, nrand_wr, nrand_rd;
    integer    sel, rbase;
    reg        rwr;
    reg [11:0] raddr;
    reg [31:0] rwdata;
    reg [3:0]  rwstrb;
    integer    hold_i, guard2;

    initial begin
        checks = 0; fails = 0; cyc = 0;
        in_txn = 0; txn_wr = 0; txn_wlast = 1; txn_expect_to = 0;
        aw_done = 0; w_done = 0; ar_done = 0; nocnt = 0;
        n_wr = 0; n_rd = 0; n_aw_hs = 0; n_w_hs = 0; n_b_hs = 0; n_ar_hs = 0; n_r_hs = 0;
        n_okay = 0; n_slverr = 0; n_decerr = 0; n_timeouts = 0; n_idle_bvalid = 0;
        fault_mode = 2'd0; resp_allow = 1'b1; m_wlast = 1'b1;
        cmd_valid = 1'b0; cmd_write = 1'b0; cmd_addr = 12'h0; cmd_wdata = 32'h0; cmd_wstrb = 4'hF;
        rst_n = 1'b0;

        reset_dut;

        // ============ 相位 1：写后读回（正常从机） ============
        c0 = cyc; k0 = checks; f0 = fails;
        send_cmd(1'b1, 12'h004, 32'h12345678, 4'hF);
        wait_resp(rc, rd, rto);
        chk(rc === 2'b00 && rto === 1'b0, "p1 write OKAY");
        send_cmd(1'b0, 12'h004, 32'h0, 4'h0);
        wait_resp(rc, rd, rto);
        chk(rc === 2'b00 && rto === 1'b0 && rd === 32'h12345678, "p1 readback 0x12345678");
        @(negedge clk);   // 让本相位最后一个上升沿的断言计入本相位
        $display("PHASE directed_write_read_ok: cycles=%0d checks=%0d fails=%0d | write 0x004 OKAY, readback=0x%08x",
                 cyc - c0, checks - k0, fails - f0, rd);

        // ============ 相位 2：只读寄存器读 ============
        c0 = cyc; k0 = checks; f0 = fails;
        send_cmd(1'b0, 12'h044, 32'h0, 4'h0);
        wait_resp(rc, rd, rto);
        chk(rc === 2'b00 && rd === 32'hA5A50001, "p2 RO read 0xA5A50001");
        @(negedge clk);   // 让本相位最后一个上升沿的断言计入本相位
        $display("PHASE directed_read_ro: cycles=%0d checks=%0d fails=%0d | 0x044 -> 0x%08x",
                 cyc - c0, checks - k0, fails - f0, rd);

        // ============ 相位 3：SLVERR 传播（只读区写、未对齐读、WLAST=0 写） ============
        c0 = cyc; k0 = checks; f0 = fails;
        send_cmd(1'b1, 12'h044, 32'hDEADBEEF, 4'hF);
        wait_resp(rc, rd, rto);
        chk(rc === 2'b10 && rto === 1'b0 && rd === 32'h0, "p3 RO write SLVERR");
        send_cmd(1'b0, 12'h002, 32'h0, 4'h0);
        wait_resp(rc, rd, rto);
        chk(rc === 2'b10 && rd === 32'h0, "p3 misaligned read SLVERR rdata=0");
        m_wlast = 1'b0;
        send_cmd(1'b1, 12'h010, 32'hDEADBEEF, 4'hF);
        wait_resp(rc, rd, rto);
        chk(rc === 2'b10, "p3 WLAST=0 write SLVERR");
        m_wlast = 1'b1;
        send_cmd(1'b0, 12'h010, 32'h0, 4'h0);
        wait_resp(rc, rd, rto);
        chk(rc === 2'b00 && rd === 32'h0, "p3 failed write did not stick");
        @(negedge clk);   // 让本相位最后一个上升沿的断言计入本相位
        $display("PHASE directed_slverr: cycles=%0d checks=%0d fails=%0d | RO write, misaligned read, WLAST=0 all SLVERR",
                 cyc - c0, checks - k0, fails - f0);

        // ============ 相位 4：DECERR 传播（未映射空洞） ============
        c0 = cyc; k0 = checks; f0 = fails;
        send_cmd(1'b1, 12'h080, 32'h1, 4'hF);
        wait_resp(rc, rd, rto);
        chk(rc === 2'b11 && rd === 32'h0, "p4 unmapped write DECERR");
        send_cmd(1'b0, 12'h0C0, 32'h0, 4'h0);
        wait_resp(rc, rd, rto);
        chk(rc === 2'b11 && rd === 32'h0, "p4 unmapped read DECERR rdata=0");
        @(negedge clk);   // 让本相位最后一个上升沿的断言计入本相位
        $display("PHASE directed_decerr: cycles=%0d checks=%0d fails=%0d | 0x080 write & 0x0C0 read DECERR",
                 cyc - c0, checks - k0, fails - f0);

        // ============ 相位 5：SLOW 故障注入（请求反压 3 拍 + 响应延迟 4 拍） ============
        c0 = cyc; k0 = checks; f0 = fails;
        fault_mode = 2'd1;
        t0 = cyc;
        send_cmd(1'b1, 12'h008, 32'hCAFEBABE, 4'hF);
        wait_resp(rc, rd, rto);
        lat = cyc - t0;
        chk(rc === 2'b00 && rto === 1'b0, "p5 slow write OKAY");
        chk(lat >= 7, "p5 slow write took backpressure cycles");
        send_cmd(1'b0, 12'h008, 32'h0, 4'h0);
        wait_resp(rc, rd, rto);
        chk(rc === 2'b00 && rd === 32'hCAFEBABE, "p5 slow readback 0xCAFEBABE");
        fault_mode = 2'd0;
        @(negedge clk);   // 让本相位最后一个上升沿的断言计入本相位
        $display("PHASE directed_slow_backpressure: cycles=%0d checks=%0d fails=%0d | lat=%0d readback=0x%08x",
                 cyc - c0, checks - k0, fails - f0, lat, rd);

        // ============ 相位 6：主机侧反压（resp_allow=0 压 BREADY 6 拍） ============
        c0 = cyc; k0 = checks; f0 = fails;
        resp_allow = 1'b0;
        send_cmd(1'b1, 12'h00C, 32'h0BADF00D, 4'hF);
        guard2 = 0;
        while ((m_bvalid !== 1'b1) && (guard2 < 40)) begin @(negedge clk); guard2 = guard2 + 1; end
        chk(m_bvalid === 1'b1, "p6 BVALID arrives while resp_allow=0");
        chk(m_bready === 1'b0, "p6 BREADY stays low under resp_allow=0");
        hold_i = 0;
        for (hold_i = 0; hold_i < 6; hold_i = hold_i + 1) begin
            @(negedge clk);
            chk(m_bvalid === 1'b1 && m_bready === 1'b0 && resp_timeout === 1'b0, "p6 B held while stalled");
        end
        resp_allow = 1'b1;
        wait_resp(rc, rd, rto);
        chk(rc === 2'b00 && rto === 1'b0, "p6 stalled write still OKAY, no timeout");
        send_cmd(1'b0, 12'h00C, 32'h0, 4'h0);
        wait_resp(rc, rd, rto);
        chk(rc === 2'b00 && rd === 32'h0BADF00D, "p6 readback 0x0BADF00D");
        @(negedge clk);   // 让本相位最后一个上升沿的断言计入本相位
        $display("PHASE directed_resp_hold: cycles=%0d checks=%0d fails=%0d | held 6 with BREADY=0, no timeout, 0x%08x",
                 cyc - c0, checks - k0, fails - f0, rd);

        // ============ 相位 7：写响应丢失 -> 超时；恢复后晚到 BVALID 不被吞 ============
        c0 = cyc; k0 = checks; f0 = fails;
        fault_mode = 2'd2;
        t0 = cyc;
        send_cmd(1'b1, 12'h000, 32'h11112222, 4'hF);
        wait_resp(rc, rd, rto);
        lat = cyc - t0;
        chk(rto === 1'b1 && rc === 2'b00 && rd === 32'h0, "p7 write timeout result");
        // 恢复直通：从机内部 bvalid 仍挂着，主机在空闲态必须不接
        fault_mode = 2'd0;
        n_idle_bvalid = 0;
        for (hold_i = 0; hold_i < 6; hold_i = hold_i + 1) begin
            @(negedge clk);
            chk(resp_valid === 1'b0, "p7 no result pulse while idle");
        end
        chk(n_idle_bvalid >= 5, "p7 late BVALID visible on bus while idle");
        chk(busy === 1'b0 && m_bready === 1'b0 && cmd_ready === 1'b1, "p7 late BVALID not consumed");
        chk(resp_valid === 1'b0, "p7 no new result pulse from late B");
        @(negedge clk);   // 让本相位最后一个上升沿的断言计入本相位
        $display("PHASE directed_timeout_write: cycles=%0d checks=%0d fails=%0d | timeout after 16 blank, late BVALID ignored",
                 cyc - c0, checks - k0, fails - f0);

        // ============ 相位 8：读响应丢失 -> 超时 ============
        reset_dut;
        c0 = cyc; k0 = checks; f0 = fails;
        fault_mode = 2'd3;
        t0 = cyc;
        send_cmd(1'b0, 12'h020, 32'h0, 4'h0);
        wait_resp(rc, rd, rto);
        lat = cyc - t0;
        chk(rto === 1'b1 && rc === 2'b00 && rd === 32'h0, "p8 read timeout result");
        @(negedge clk);   // 让本相位最后一个上升沿的断言计入本相位
        $display("PHASE directed_timeout_read: cycles=%0d checks=%0d fails=%0d | timeout after %0d blank cycles",
                 cyc - c0, checks - k0, fails - f0, TIMEOUT_CYCLES);

        // ============ 相位 9：outstanding = 1（上一笔未收尾就挂下一笔，必须等） ============
        reset_dut;
        c0 = cyc; k0 = checks; f0 = fails;
        send_cmd(1'b1, 12'h000, 32'hA5A51234, 4'hF);
        // 不等待结果，立刻在命令口挂第二笔读
        t0 = cyc;
        cmd_valid = 1'b1; cmd_write = 1'b0; cmd_addr = 12'h000; cmd_wdata = 32'h0; cmd_wstrb = 4'h0;
        guard2 = 0;
        @(negedge clk);
        while ((resp_valid !== 1'b1) && (guard2 < 100)) begin
            chk(cmd_ready === 1'b0, "p9 cmd_ready low while first txn outstanding");
            chk(!m_arvalid, "p9 no AR issued before first write completes");
            guard2 = guard2 + 1;
            @(negedge clk);
        end
        lat = cyc - t0;
        chk(resp_valid === 1'b1 && resp_code === 2'b00, "p9 first (write) result OKAY");
        chk(cmd_ready === 1'b1, "p9 cmd_ready returns on result cycle");
        chk(lat >= 2, "p9 second cmd waited for first txn");
        @(negedge clk);
        cmd_valid = 1'b0;
        wait_resp(rc, rd, rto);
        chk(rc === 2'b00 && rd === 32'hA5A51234, "p9 second (read) accepted after first completed");
        @(negedge clk);   // 让本相位最后一个上升沿的断言计入本相位
        $display("PHASE directed_outstanding1: cycles=%0d checks=%0d fails=%0d | 2nd cmd held off %0d cycles, read=0x%08x",
                 cyc - c0, checks - k0, fails - f0, lat, rd);

        // ============ 相位 10：3000 拍随机（正常 / SLOW 混合、随机 resp_allow） ============
        reset_dut;
        c0 = cyc; k0 = checks; f0 = fails;
        n_rand = 0; nrand_wr = 0; nrand_rd = 0;
        while ((cyc - c0) < 3000) begin
            n_rand = n_rand + 1;
            r = $random & 32'h7fffffff;
            fault_mode = ((r % 4) == 0) ? 2'd1 : 2'd0;
            r = $random & 32'h7fffffff;
            rwr = ((r % 2) == 0);
            sel = r % 20;
            rbase = ($random & 32'h7fffffff) % 16;
            if (sel < 9)       raddr = rbase * 4;                         // 45% 读写寄存器
            else if (sel < 12) raddr = 12'h040 + rbase * 4;               // 15% 只读寄存器
            else if (sel < 15) raddr = 12'h080 + rbase * 4;               // 15% 未映射空洞
            else if (sel < 17) raddr = (rbase * 4) | (12'h001 + (sel - 15)); // 10% 未对齐
            else               raddr = rbase * 4;                         // 15% 读写寄存器
            rwdata = $random;
            rwstrb = ($random & 4'hF);
            if (!rwr) rwstrb = 4'h0;
            send_cmd(rwr, raddr, rwdata, rwstrb);
            wait_resp_rand_allow(rc, rd, rto);
            if (rwr) nrand_wr = nrand_wr + 1; else nrand_rd = nrand_rd + 1;
            // 随机插空拍
            r = $random & 32'h7fffffff;
            if ((r % 4) == 0) @(negedge clk);
            if ((r % 7) == 0) @(negedge clk);
        end
        fault_mode = 2'd0;
        resp_allow = 1'b1;
        @(negedge clk);
        @(negedge clk);          // 让最后一笔的结果脉冲过完上升沿，计数补齐
        $display("PHASE random: cycles=%0d writes=%0d reads=%0d checks=%0d fails=%0d",
                 cyc - c0, nrand_wr, nrand_rd, checks - k0, fails - f0);
        $display("  RESP okay=%0d slverr=%0d decerr=%0d | timeouts=%0d",
                 n_okay, n_slverr, n_decerr, n_timeouts);
        $display("  HANDSHAKE aw=%0d w=%0d b=%0d ar=%0d r=%0d | cmds write=%0d read=%0d",
                 n_aw_hs, n_w_hs, n_b_hs, n_ar_hs, n_r_hs, n_wr, n_rd);

        $display("TOTAL writes=%0d writes_b=%0d reads=%0d reads_r=%0d timeouts=%0d",
                 n_wr, n_b_hs, n_rd, n_r_hs, n_timeouts);
        $display("RESULT=%0s checks=%0d fails=%0d", (fails == 0) ? "PASS" : "FAIL", checks, fails);
        $finish;
    end

    // 全局看门狗
    initial begin
        #2000000;
        $display("FAIL watchdog timeout");
        $display("RESULT=FAIL checks=%0d fails=%0d", checks, fails + 1);
        $finish;
    end

endmodule
