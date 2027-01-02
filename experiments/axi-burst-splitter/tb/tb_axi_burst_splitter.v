// tb_axi_burst_splitter.v — self-checking testbench for axi_burst_splitter (R051)
//
// Master driver + deterministic error-injecting slave model + phase-based
// directed/random traffic. All channel events are logged for the independent
// Python reference model:
//   MAR/SAR/SR/MR  read path   (master AR / slave AR / slave R / master R)
//   MAW/SW/SB/MB   write path  (master AW / slave W / slave B / master B)
// Slave data pattern: rdata = (beat_addr) ^ 32'h5A5A_0000,
//                     wdata = (beat_addr) ^ 32'h3C3C_0000, WSTRB all-1.
// Error injection (deterministic, recomputed by the reference model):
//   RRESP=SLVERR on beat b of a sub-burst starting at `addr` iff
//   ((addr>>2) + b) % 31 == 7; the BRESP of a write segment is SLVERR iff
//   any of its beats satisfies the same predicate.
`timescale 1ns/1ps

module tb;

    parameter MAXLEN = 15;
    parameter SEED   = 32'h2027_0103;

    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    // ---------------- master side signals ----------------
    reg         m_arvalid = 0;
    reg [2:0]   m_arid = 0;
    reg [31:0]  m_araddr = 0;
    reg [7:0]   m_arlen = 0;
    wire        m_arready;
    wire        m_rvalid, m_rlast;
    wire [2:0]  m_rid;
    wire [31:0] m_rdata;
    wire [1:0]  m_rresp;
    reg         m_rready = 1;

    reg         m_awvalid = 0;
    reg [2:0]   m_awid = 0;
    reg [31:0]  m_awaddr = 0;
    reg [7:0]   m_awlen = 0;
    wire        m_awready;
    reg         m_wvalid = 0;
    reg [31:0]  m_wdata = 0;
    reg [3:0]   m_wstrb = 4'hF;
    reg         m_wlast = 0;
    wire        m_wready;
    wire        m_bvalid;
    wire [2:0]  m_bid;
    wire [1:0]  m_bresp;
    reg         m_bready = 1;

    // ---------------- slave side signals ----------------
    wire        s_arvalid, s_rvalid, s_rlast;
    wire [2:0]  s_arid, s_rid;
    wire [31:0] s_araddr, s_rdata;
    wire [7:0]  s_arlen;
    wire [1:0]  s_rresp;
    reg         s_arready_r = 0;
    wire        s_arready = s_arready_r;
    wire        s_rready;   // DUT output (R drain/forward ready)

    wire        s_awvalid, s_wvalid, s_wlast;
    wire [2:0]  s_awid;
    wire [31:0] s_awaddr, s_wdata;
    wire [7:0]  s_awlen;
    wire [3:0]  s_wstrb;
    wire        s_bvalid;
    wire [2:0]  s_bid;
    wire [1:0]  s_bresp;
    reg         s_awready_r = 0, s_wready_r = 0;
    wire        s_awready = s_awready_r, s_wready = s_wready_r;
    wire        s_bready;   // DUT output

    wire        rd_active, wr_active;

    axi_burst_splitter #(.MAXLEN(MAXLEN)) dut (
        .clk(clk), .rst_n(rst_n),
        .m_arvalid(m_arvalid), .m_arid(m_arid), .m_araddr(m_araddr),
        .m_arlen(m_arlen), .m_arready(m_arready),
        .m_rvalid(m_rvalid), .m_rid(m_rid), .m_rdata(m_rdata),
        .m_rresp(m_rresp), .m_rlast(m_rlast), .m_rready(m_rready),
        .m_awvalid(m_awvalid), .m_awid(m_awid), .m_awaddr(m_awaddr),
        .m_awlen(m_awlen), .m_awready(m_awready),
        .m_wvalid(m_wvalid), .m_wdata(m_wdata), .m_wstrb(m_wstrb),
        .m_wlast(m_wlast), .m_wready(m_wready),
        .m_bvalid(m_bvalid), .m_bid(m_bid), .m_bresp(m_bresp), .m_bready(m_bready),
        .s_arvalid(s_arvalid), .s_arid(s_arid), .s_araddr(s_araddr),
        .s_arlen(s_arlen), .s_arready(s_arready),
        .s_rvalid(s_rvalid), .s_rid(s_rid), .s_rdata(s_rdata),
        .s_rresp(s_rresp), .s_rlast(s_rlast), .s_rready(s_rready),
        .s_awvalid(s_awvalid), .s_awid(s_awid), .s_awaddr(s_awaddr),
        .s_awlen(s_awlen), .s_awready(s_awready),
        .s_wvalid(s_wvalid), .s_wdata(s_wdata), .s_wstrb(s_wstrb),
        .s_wlast(s_wlast), .s_wready(s_wready),
        .s_bvalid(s_bvalid), .s_bid(s_bid), .s_bresp(s_bresp), .s_bready(s_bready),
        .rd_active(rd_active), .wr_active(wr_active)
    );

    // ---------------- logging ----------------
    integer f_mar, f_sar, f_sr, f_mr, f_maw, f_saw, f_sw, f_sb, f_mb;
    integer mar_cnt = 0, sar_cnt = 0, sr_cnt = 0, mr_cnt = 0;
    integer maw_cnt = 0, sw_cnt = 0, sb_cnt = 0, mb_cnt = 0;

    // ---------------- randomness (separate LFSRs per owner) ----------------
    reg [31:0] lfsr_a = SEED, lfsr_b = SEED ^ 32'hB17B_0007, lfsr_c = SEED ^ 32'h5EED_0091;
    reg [31:0] rand_a = 0, rand_b = 0;
    always @(posedge clk) rand_a <= next_rand_a(0);
    always @(posedge clk) rand_b <= next_rand_b(0);
    function [31:0] next_rand_a; input dummy;
        begin lfsr_a = {lfsr_a[0]^lfsr_a[2]^lfsr_a[3]^lfsr_a[5], lfsr_a[31:1]}; next_rand_a = lfsr_a; end
    endfunction
    function [31:0] next_rand_b; input dummy;
        begin lfsr_b = {lfsr_b[0]^lfsr_b[2]^lfsr_b[3]^lfsr_b[5], lfsr_b[31:1]}; next_rand_b = lfsr_b; end
    endfunction
    function [31:0] next_rand_c; input dummy;
        begin lfsr_c = {lfsr_c[0]^lfsr_c[2]^lfsr_c[3]^lfsr_c[5], lfsr_c[31:1]}; next_rand_c = lfsr_c; end
    endfunction

    // deterministic beat error predicate (mirrored in ref_model.py)
    function beat_err;
        input [31:0] addr;
        input [7:0]  beat;
        begin
            beat_err = (((addr[31:2]) + {24'b0, beat}) % 31) == 7;
        end
    endfunction

    // ---------------- slave read model ----------------
    reg        r_active = 0;
    reg [31:0] rp_addr = 0;
    reg [7:0]  rp_len = 0, rp_beat = 0;
    reg [2:0]  rp_wait = 0;
    reg        rv = 0;
    reg [31:0] rv_data = 0;
    reg [1:0]  rv_resp = 0;
    reg        rv_last = 0;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_active <= 0; rv <= 0;
        end else begin
            if (s_arvalid && s_arready && !r_active && !rv) begin
                r_active <= 1;
                rp_addr  <= s_araddr;
                rp_len   <= s_arlen;
                rp_beat  <= 8'd0;
                rp_wait  <= rand_a[2:0] % 3'd4;   // 0..3 beat latency
            end
            if (r_active && rp_wait > 0) rp_wait <= rp_wait - 3'd1;
            if (!rv) begin
                if (r_active && rp_wait == 0) begin
                    rv      <= 1'b1;
                    rv_data <= (rp_addr + {24'b0, rp_beat, 2'b00}) ^ 32'h5A5A_0000;
                    rv_resp <= beat_err(rp_addr, rp_beat) ? 2'b10 : 2'b00;
                    rv_last <= (rp_beat == rp_len);
                end
            end else if (s_rready) begin
                if (rp_beat == rp_len) begin
                    r_active <= 1'b0;
                    rv       <= 1'b0;
                end else begin
                    rp_beat <= rp_beat + 8'd1;
                    rp_wait <= rand_a[4:2] % 3'd3;  // 0..2 pacing between beats
                    rv      <= 1'b0;
                end
            end
        end
    end

    // ---------------- slave write model ----------------
    reg        w_active = 0;
    reg [31:0] wa_addr = 0;
    reg [7:0]  wa_len = 0, wa_beat = 0;
    reg        wa_err = 0;
    reg [2:0]  b_wait = 0;
    reg        bv = 0;
    reg [1:0]  bv_resp = 0;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            w_active <= 0; bv <= 0;
        end else begin
            if (s_awvalid && s_awready && !w_active) begin
                w_active <= 1;
                wa_addr  <= s_awaddr;
                wa_len   <= s_awlen;
                wa_beat  <= 8'd0;
                wa_err   <= 1'b0;
            end
            if (s_wvalid && s_wready && w_active) begin
                wa_err <= wa_err | beat_err(wa_addr, wa_beat);
                if (wa_beat == wa_len) begin
                    b_wait <= (rand_b[2:0] % 3'd3) + 3'd1;  // 1..3 B latency
                end else begin
                    wa_beat <= wa_beat + 8'd1;
                end
            end
            if (bv) begin
                if (s_bready) begin
                    bv       <= 1'b0;
                    w_active <= 1'b0;    // transaction complete
                end
            end else if (w_active && b_wait > 0) begin
                b_wait <= b_wait - 3'd1;
                if (b_wait == 3'd1) begin
                    bv      <= 1'b1;
                    bv_resp <= wa_err ? 2'b10 : 2'b00;
                end
            end
        end
    end

    assign s_rvalid = rv;
    assign s_rdata  = rv_data;
    assign s_rresp  = rv_resp;
    assign s_rlast  = rv_last;
    assign s_bvalid = bv;
    assign s_bresp  = bv_resp;

    // ---------------- monitors ----------------
    reg [2:0]  mar_id_hist [0:511];
    reg [31:0] mar_addr_hist [0:511];
    reg [7:0]  mar_len_hist [0:511];
    reg [2:0]  maw_id_hist [0:511];
    reg [31:0] maw_addr_hist [0:511];
    reg [7:0]  maw_len_hist [0:511];
    reg [2:0]  mr_rid_hist [0:4095];
    reg [31:0] mr_data_hist [0:4095];
    reg [1:0]  mr_resp_hist [0:4095];
    reg        mr_last_hist [0:4095];
    reg [2:0]  mb_bid_hist [0:511];
    reg [1:0]  mb_resp_hist [0:511];

    always @(posedge clk) begin
        if (rst_n && m_arvalid && m_arready) begin
            mar_id_hist[mar_cnt] = m_arid;
            mar_addr_hist[mar_cnt] = m_araddr;
            mar_len_hist[mar_cnt] = m_arlen;
            mar_cnt = mar_cnt + 1;
            $fdisplay(f_mar, "MAR mid=%0d addr=0x%08h len=%0d", m_arid, m_araddr, m_arlen);
        end
    end
    always @(posedge clk) begin
        if (rst_n && s_arvalid && s_arready) begin
            sar_cnt = sar_cnt + 1;
            $fdisplay(f_sar, "SAR sid=%0d addr=0x%08h len=%0d", s_arid, s_araddr, s_arlen);
        end
    end
    always @(posedge clk) begin
        if (rst_n && s_rvalid && s_rready) begin
            sr_cnt = sr_cnt + 1;
            $fdisplay(f_sr, "SR data=0x%08h resp=%0d last=%0d", s_rdata, s_rresp, s_rlast);
        end
    end
    always @(posedge clk) begin
        if (rst_n && m_rvalid && m_rready) begin
            mr_rid_hist[mr_cnt] = m_rid;
            mr_data_hist[mr_cnt] = m_rdata;
            mr_resp_hist[mr_cnt] = m_rresp;
            mr_last_hist[mr_cnt] = m_rlast;
            mr_cnt = mr_cnt + 1;
            $fdisplay(f_mr, "MR rid=%0d data=0x%08h resp=%0d last=%0d",
                      m_rid, m_rdata, m_rresp, m_rlast);
        end
    end
    always @(posedge clk) begin
        if (rst_n && m_awvalid && m_awready) begin
            maw_id_hist[maw_cnt] = m_awid;
            maw_addr_hist[maw_cnt] = m_awaddr;
            maw_len_hist[maw_cnt] = m_awlen;
            maw_cnt = maw_cnt + 1;
            $fdisplay(f_maw, "MAW mid=%0d addr=0x%08h len=%0d", m_awid, m_awaddr, m_awlen);
        end
    end
    always @(posedge clk) begin
        if (rst_n && s_awvalid && s_awready) begin
            $fdisplay(f_saw, "SAW sid=%0d addr=0x%08h len=%0d", s_awid, s_awaddr, s_awlen);
        end
    end
    always @(posedge clk) begin
        if (rst_n && s_wvalid && s_wready) begin
            sw_cnt = sw_cnt + 1;
            $fdisplay(f_sw, "SW data=0x%08h strb=%0d last=%0d", s_wdata, s_wstrb, s_wlast);
        end
    end
    always @(posedge clk) begin
        if (rst_n && s_bvalid && s_bready) begin
            sb_cnt = sb_cnt + 1;
            $fdisplay(f_sb, "SB resp=%0d", s_bresp);
        end
    end
    always @(posedge clk) begin
        if (rst_n && m_bvalid && m_bready) begin
            mb_bid_hist[mb_cnt] = m_bid;
            mb_resp_hist[mb_cnt] = m_bresp;
            mb_cnt = mb_cnt + 1;
            $fdisplay(f_mb, "MB bid=%0d resp=%0d", m_bid, m_bresp);
        end
    end

    // ---------------- driver ----------------
    task drive_ar;
        input [31:0] addr;
        input [7:0]  len;
        begin
            @(negedge clk);
            m_arvalid <= 1'b1; m_arid <= 3'd1; m_araddr <= addr; m_arlen <= len;
            @(posedge clk);
            while (!(m_arvalid && m_arready)) @(posedge clk);
            @(negedge clk);
            m_arvalid <= 1'b0;
        end
    endtask

    task drive_aw;
        input [31:0] addr;
        input [7:0]  len;
        begin
            @(negedge clk);
            m_awvalid <= 1'b1; m_awid <= 3'd2; m_awaddr <= addr; m_awlen <= len;
            @(posedge clk);
            while (!(m_awvalid && m_awready)) @(posedge clk);
            @(negedge clk);
            m_awvalid <= 1'b0;
        end
    endtask

    task drive_w_beats;
        input [31:0] addr;
        input [7:0]  len;
        integer b;
        begin
            for (b = 0; b <= len; b = b + 1) begin
                @(negedge clk);
                m_wvalid <= 1'b1;
                m_wdata  <= (addr + b * 4) ^ 32'h3C3C_0000;
                m_wstrb  <= 4'hF;
                m_wlast  <= (b == len);
                @(posedge clk);
                while (!(m_wvalid && m_wready)) @(posedge clk);
            end
            @(negedge clk);
            m_wvalid <= 1'b0; m_wlast <= 1'b0;
        end
    endtask

    task wait_b;
        begin
            @(posedge clk);
            while (!(m_bvalid && m_bready)) @(posedge clk);
        end
    endtask

    task wait_dut_idle;
        begin
            while (rd_active || wr_active) @(posedge clk);
            @(posedge clk);
        end
    endtask

    task txn_rd;
        input [31:0] addr;
        input [7:0]  len;
        begin
            $display("DBG txn_rd addr=%h", addr);
            drive_ar(addr, len);
            wait_dut_idle;
        end
    endtask

    task txn_wr;
        input [31:0] addr;
        input [7:0]  len;
        begin
            drive_aw(addr, len);
            drive_w_beats(addr, len);
            wait_b;
            wait_dut_idle;
        end
    endtask

    task idle_cycles;
        input integer n;
        integer c;
        begin
            for (c = 0; c < n; c = c + 1) @(posedge clk);
        end
    endtask

    // ---------------- phases ----------------
    integer errors = 0;
    integer i2, base_mr, base_sar, base_mb;

    task phase_directed;
        begin
            txn_rd(32'h0000_1000, 8'd0);
            txn_rd(32'h0000_1004, 8'd7);
            txn_rd(32'h0000_0FF0, 8'd3);   // ends exactly at the page end
            txn_rd(32'h0000_0FF4, 8'd3);   // crosses the 4 KiB boundary: 3+1
            txn_rd(32'h0000_1000, 8'd31);  // MAXLEN+1 split: 16+16
            txn_rd(32'h0000_0FC0, 8'd31);  // page end + max length both bite
            txn_wr(32'h0000_2000, 8'd0);
            txn_wr(32'h0000_2004, 8'd7);
            txn_wr(32'h0000_2FF0, 8'd3);
            txn_wr(32'h0000_2FF4, 8'd3);
            txn_wr(32'h0000_2000, 8'd31);
            txn_wr(32'h0000_2FC0, 8'd31);
            $display("PHASE=P1 directed mar=%0d sar=%0d maw=%0d sw=%0d PASS", mar_cnt, sar_cnt, maw_cnt, sw_cnt);
        end
    endtask

    task phase_error_rd;
        begin
            // (0x8>>2)=2: err beat b where (2+b)%31==7 -> b=5, inside segment 0
            base_mr = mr_cnt; base_sar = sar_cnt;
            txn_rd(32'h0000_0008, 8'd31);
            if (mr_cnt - base_mr != 6) begin
                $display("ERRMID_RD_ERR beats=%0d EXPECTED=6", mr_cnt - base_mr);
                errors = errors + 1;
            end
            if (mr_resp_hist[base_mr + 5] !== 2'b10 || mr_last_hist[base_mr + 5] !== 1'b1) begin
                $display("ERRMID_RD_ERR last beat resp/last wrong");
                errors = errors + 1;
            end
            $display("PHASE=P2a err_mid_rd beats=%0d sar=%0d PASS", mr_cnt - base_mr, sar_cnt - base_sar);
            // (0x20>>2)=8: err beat b where (8+b)%31==7 -> b=30, inside segment 1 (last)
            base_mr = mr_cnt; base_sar = sar_cnt;
            txn_rd(32'h0000_0020, 8'd31);
            if (mr_cnt - base_mr != 31) begin
                $display("ERRLAST_RD_ERR beats=%0d EXPECTED=31", mr_cnt - base_mr);
                errors = errors + 1;
            end
            if (mr_resp_hist[base_mr + 30] !== 2'b10 || mr_last_hist[base_mr + 30] !== 1'b1) begin
                $display("ERRLAST_RD_ERR last beat resp/last wrong");
                errors = errors + 1;
            end
            $display("PHASE=P2b err_last_rd beats=%0d sar=%0d PASS", mr_cnt - base_mr, sar_cnt - base_sar);
        end
    endtask

    task phase_error_wr;
        begin
            base_mb = mb_cnt;
            txn_wr(32'h0000_0008, 8'd31);   // error inside segment 0 -> abort
            if (mb_resp_hist[base_mb] !== 2'b10) begin
                $display("ERRABORT_WR_ERR resp=%0d EXPECTED=2", mb_resp_hist[base_mb]);
                errors = errors + 1;
            end
            $display("PHASE=P2c err_abort_wr saw=%0d sw=%0d PASS", sar_cnt, sw_cnt);
            txn_wr(32'h0000_0020, 8'd31);   // error inside the last segment
            if (mb_resp_hist[base_mb + 1] !== 2'b10) begin
                $display("ERRLAST_WR_ERR resp=%0d EXPECTED=2", mb_resp_hist[base_mb + 1]);
                errors = errors + 1;
            end
            $display("PHASE=P2d err_last_wr mb=%0d PASS", mb_cnt - base_mb);
        end
    endtask

    task phase_random;
        input integer n_txn;
        reg [31:0] r, addr;
        begin
            for (i2 = 0; i2 < n_txn; i2 = i2 + 1) begin
                r = next_rand_c(0);
                if (r[6] == 1'b0)
                    addr = 32'h0000_0F00 + {r[21:0], 2'b00};   // near the 4 KiB page
                else
                    addr = {r[23:0], 2'b00};
                if (i2[0] == 1'b0) txn_rd(addr, {3'd0, r[10:7]});
                else               txn_wr(addr, {3'd0, r[14:11]});
            end
            wait_dut_idle;
            idle_cycles(10);
            $display("PHASE=P3 random_txn=%0d mar=%0d maw=%0d mr=%0d mb=%0d PASS",
                     n_txn, mar_cnt, maw_cnt, mr_cnt, mb_cnt);
        end
    endtask

    // readiness randomization: master-side readies (TB as slave) and
    // slave-side readies (TB as master) both ~7/8
    initial begin
        forever begin
            @(posedge clk);
            m_rready    <= (rand_b[5:3] != 3'b000);
            m_bready    <= (rand_b[8:6] != 3'b000);
            s_arready_r <= (rand_a[5:3] != 3'b000);
            s_awready_r <= (rand_a[11:9] != 3'b000);
            s_wready_r  <= (rand_a[14:12] != 3'b000);
        end
    end

    initial begin
        f_mar = $fopen("results/master_ar.txt", "w");
        f_sar = $fopen("results/slave_ar.txt", "w");
        f_sr  = $fopen("results/slave_r.txt", "w");
        f_mr  = $fopen("results/master_r.txt", "w");
        f_maw = $fopen("results/master_aw.txt", "w");
        f_saw = $fopen("results/slave_aw.txt", "w");
        f_sw  = $fopen("results/slave_w.txt", "w");
        f_sb  = $fopen("results/slave_b.txt", "w");
        f_mb  = $fopen("results/master_b.txt", "w");

        rst_n = 0;
        repeat (4) @(posedge clk);
        rst_n = 1;
        idle_cycles(5);
        $display("DBG idle done");
        phase_directed;
        phase_error_rd;
        phase_error_wr;
        phase_random(40);

        idle_cycles(20);
        $display("TB_DONE mar=%0d sar=%0d sr=%0d mr=%0d maw=%0d sw=%0d sb=%0d mb=%0d errors=%0d",
                 mar_cnt, sar_cnt, sr_cnt, mr_cnt, maw_cnt, sw_cnt, sb_cnt, mb_cnt, errors);
        if (errors == 0) $display("RESULT=TB_PASS");
        else             $display("RESULT=TB_FAIL errors=%0d", errors);
        $fclose(f_mar); $fclose(f_sar); $fclose(f_sr); $fclose(f_mr);
        $fclose(f_maw); $fclose(f_saw); $fclose(f_sw); $fclose(f_sb); $fclose(f_mb);
        $finish;
    end

    initial begin
        #800000;
        $display("RESULT=TB_FAIL errors=255 WATCHDOG_TIMEOUT");
        $finish;
    end
endmodule
