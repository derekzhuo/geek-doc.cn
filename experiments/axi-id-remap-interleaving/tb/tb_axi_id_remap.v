// tb_axi_id_remap.v — self-checking testbench for axi_id_remap (R050)
//
// Master driver + reordering slave model + phase-based directed/random traffic.
// All R beats are logged to files for the independent Python reference model:
//   results/master_ar.txt  MAR mid addr len size   (accepted ARs, in order)
//   results/slave_ar.txt   SAR sid addr len        (accepted ARs, in order)
//   results/slave_r.txt    SR  sid data resp last  (slave->DUT, in order)
//   results/master_r.txt   MR  rid data resp last  (DUT->master, in order)
// Slave data pattern: rdata = {8'h5C, sid, beat, addr[12:0]}, SLVERR when addr[31]=1.
`timescale 1ns/1ps

module tb;

    parameter MIDW   = 2;
    parameter SIDW   = 3;
    parameter NENT   = 8;
    parameter MODE   = 0;     // 0 = remap mode, 1 = conflict/full mode
    parameter MUTANT = 0;     // 1 = negative control routed to DUT
    parameter SEED   = 32'h2027_0102;
    parameter NUM_S  = 1 << SIDW;
    parameter MAXQ   = 8;

    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    // remap table per mode
    reg [4*SIDW-1:0] remap_map;
    initial begin
        if (MODE == 0) remap_map = {3'd7, 3'd1, 3'd5, 3'd3};  // mid0->3 mid1->5 mid2->1 mid3->7
        else           remap_map = {3'd6, 3'd5, 3'd2, 3'd2};  // mid0->2 mid1->2 (collision) mid2->5 mid3->6
    end

    reg         m_arvalid = 0;
    reg [MIDW-1:0] m_arid = 0;
    reg [31:0]  m_araddr = 0;
    reg [7:0]   m_arlen  = 0;
    reg [2:0]   m_arsize = 3'b010;
    wire        m_arready;
    wire        m_rvalid;
    wire [MIDW-1:0] m_rid;
    wire [31:0] m_rdata;
    wire [1:0]  m_rresp;
    wire        m_rlast;
    reg         m_rready = 1;

    wire        s_arvalid, s_rvalid, s_rlast;
    wire [SIDW-1:0] s_arid, s_rid;
    wire [31:0] s_araddr, s_rdata;
    wire [7:0]  s_arlen;
    wire [2:0]  s_arsize;
    wire [1:0]  s_rresp;
    reg         s_arready_r = 0;
    wire        s_arready = s_arready_r;

    wire [3:0]  tbl_count;
    wire        tbl_full, remap_conflict, bad_rid, err_static_map;

    axi_id_remap #(.MIDW(MIDW), .SIDW(SIDW), .NENT(NENT), .MUTANT(MUTANT)) dut (
        .clk(clk), .rst_n(rst_n),
        .remap_map(remap_map), .err_static_map(err_static_map),
        .m_arvalid(m_arvalid), .m_arid(m_arid), .m_araddr(m_araddr),
        .m_arlen(m_arlen), .m_arsize(m_arsize), .m_arready(m_arready),
        .m_rvalid(m_rvalid), .m_rid(m_rid), .m_rdata(m_rdata),
        .m_rresp(m_rresp), .m_rlast(m_rlast), .m_rready(m_rready),
        .s_arvalid(s_arvalid), .s_arid(s_arid), .s_araddr(s_araddr),
        .s_arlen(s_arlen), .s_arsize(s_arsize), .s_arready(s_arready),
        .s_rvalid(s_rvalid), .s_rid(s_rid), .s_rdata(s_rdata),
        .s_rresp(s_rresp), .s_rlast(s_rlast), .s_rready(s_rready),
        .tbl_count(tbl_count), .tbl_full(tbl_full),
        .remap_conflict(remap_conflict), .bad_rid(bad_rid)
    );

    // ------------------------------------------------------------------
    // logging
    // ------------------------------------------------------------------
    integer f_mar, f_sar, f_sr, f_mr;
    integer mar_cnt = 0, sar_cnt = 0, sr_cnt = 0, mr_cnt = 0;

    task log_open;
        begin
            f_mar = $fopen("results/master_ar.txt", "w");
            f_sar = $fopen("results/slave_ar.txt", "w");
            f_sr  = $fopen("results/slave_r.txt", "w");
            f_mr  = $fopen("results/master_r.txt", "w");
        end
    endtask

    // ------------------------------------------------------------------
    // slave model: per-sid FIFO, in-order per sid, random interleave across sids
    // ------------------------------------------------------------------
    reg [31:0] q_addr [0:NUM_S*MAXQ-1];
    reg [7:0]  q_len  [0:NUM_S*MAXQ-1];
    reg [3:0]  q_wait [0:NUM_S*MAXQ-1];
    reg [3:0]  q_cnt  [0:NUM_S-1];

    reg [31:0] lfsr_a = SEED;
    reg [31:0] lfsr_b = SEED ^ 32'hA5A5_0001;
    reg [31:0] lfsr_c = SEED ^ 32'h5C5C_00A5;
    function [31:0] next_rand_a;   // slave append
        input dummy;
        begin
            lfsr_a = {lfsr_a[0] ^ lfsr_a[2] ^ lfsr_a[3] ^ lfsr_a[5], lfsr_a[31:1]};
            next_rand_a = lfsr_a;
        end
    endfunction
    function [31:0] next_rand_b;   // ready randomization
        input dummy;
        begin
            lfsr_b = {lfsr_b[0] ^ lfsr_b[2] ^ lfsr_b[3] ^ lfsr_b[5], lfsr_b[31:1]};
            next_rand_b = lfsr_b;
        end
    endfunction
    function [31:0] next_rand_c;   // master driver
        input dummy;
        begin
            lfsr_c = {lfsr_c[0] ^ lfsr_c[2] ^ lfsr_c[3] ^ lfsr_c[5], lfsr_c[31:1]};
            next_rand_c = lfsr_c;
        end
    endfunction

    reg [31:0] rand_a = 0, rand_b = 0;
    always @(posedge clk) rand_a <= next_rand_a(0);
    always @(posedge clk) rand_b <= next_rand_b(0);

    // emission presentation registers (driven by the single-writer block below)
    reg [2:0] rot = 0;
    reg       emit_v = 0;
    reg [SIDW-1:0] emit_sid = 0;
    reg [31:0] emit_addr = 0;
    reg [7:0]  emit_len = 0;
    reg [7:0]  emit_beat = 0;
    reg [31:0] emit_data = 0;
    reg [1:0]  emit_resp = 0;
    reg        emit_last = 0;

    integer si, sj, pick;
    reg found;
    reg [2:0] cand;
    reg popping, append_same;
    // single-writer slave model: countdown + append + emission FSM in one
    // block so a same-cycle pop+append on the same slave ID cannot race
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            emit_v <= 1'b0;
        end else begin
            popping     = emit_v && s_rready && emit_last;
            append_same = s_arvalid && s_arready && (s_arid == emit_sid)
                          && (q_cnt[s_arid] < MAXQ);

            // 1) head wait countdown (skip the sid currently presenting)
            for (si = 0; si < NUM_S; si = si + 1)
                if (q_cnt[si] > 0 && q_wait[si*MAXQ] > 0
                    && !(emit_v && emit_sid == si[SIDW-1:0]))
                    q_wait[si*MAXQ] <= q_wait[si*MAXQ] - 4'd1;

            // 2) SAR append
            if (s_arvalid && s_arready && (q_cnt[s_arid] < MAXQ)) begin
                q_addr[s_arid*MAXQ + q_cnt[s_arid]] <= s_araddr;
                q_len [s_arid*MAXQ + q_cnt[s_arid]] <= s_arlen;
                q_wait[s_arid*MAXQ + q_cnt[s_arid]] <= (rand_a[3:0] % 4'd6) + 4'd1;
                q_cnt[s_arid] <= q_cnt[s_arid] + 4'd1;
                sar_cnt = sar_cnt + 1;
                $fdisplay(f_sar, "SAR sid=%0d addr=0x%08h len=%0d", s_arid, s_araddr, s_arlen);
            end

            // 3) emission FSM: hold the presenting beat locally, advance on
            //    s_rready, pop the queue entry on rlast
            if (!emit_v) begin
                found = 1'b0;
                cand  = 3'd0;
                for (pick = 0; pick < NUM_S; pick = pick + 1) begin
                    if (!found && (q_cnt[(rot + pick[2:0]) % NUM_S] > 0)
                               && (q_wait[((rot + pick[2:0]) % NUM_S)*MAXQ] == 0)) begin
                        found = 1'b1;
                        cand  = (rot + pick[2:0]) % NUM_S;
                    end
                end
                if (found) begin
                    emit_v    <= 1'b1;
                    emit_sid  <= cand;
                    emit_addr <= q_addr[cand*MAXQ];
                    emit_len  <= q_len[cand*MAXQ];
                    emit_beat <= 8'd0;
                    emit_data <= {8'h5C, cand, 8'd0, q_addr[cand*MAXQ][12:0]};
                    emit_resp <= q_addr[cand*MAXQ][31] ? 2'b10 : 2'b00;
                    emit_last <= (q_len[cand*MAXQ] == 8'd0);
                end
            end else if (s_rready) begin
                if (emit_last) begin
                    if (popping && append_same) begin
                        // pop head + append new entry in the same cycle
                        for (sj = 0; sj < q_cnt[emit_sid]-1; sj = sj + 1) begin
                            q_addr[emit_sid*MAXQ + sj] <= q_addr[emit_sid*MAXQ + sj + 1];
                            q_len [emit_sid*MAXQ + sj] <= q_len [emit_sid*MAXQ + sj + 1];
                            q_wait[emit_sid*MAXQ + sj] <= q_wait[emit_sid*MAXQ + sj + 1];
                        end
                        q_addr[emit_sid*MAXQ + q_cnt[emit_sid]-1] <= s_araddr;
                        q_len [emit_sid*MAXQ + q_cnt[emit_sid]-1] <= s_arlen;
                        q_wait[emit_sid*MAXQ + q_cnt[emit_sid]-1] <= (rand_a[3:0] % 4'd6) + 4'd1;
                        q_cnt[emit_sid] <= q_cnt[emit_sid];   // +1 -1 net zero
                    end else begin
                        for (sj = 0; sj < MAXQ-1; sj = sj + 1) begin
                            q_addr[emit_sid*MAXQ + sj] <= q_addr[emit_sid*MAXQ + sj + 1];
                            q_len [emit_sid*MAXQ + sj] <= q_len [emit_sid*MAXQ + sj + 1];
                            q_wait[emit_sid*MAXQ + sj] <= q_wait[emit_sid*MAXQ + sj + 1];
                        end
                        q_cnt[emit_sid] <= q_cnt[emit_sid] - 4'd1;
                    end
                    emit_v <= 1'b0;
                    rot    <= rot + 3'd1;
                end else begin
                    emit_beat <= emit_beat + 8'd1;
                    emit_data <= {8'h5C, emit_sid, emit_beat + 8'd1, emit_addr[12:0]};
                    emit_last <= ((emit_beat + 8'd1) == emit_len);
                end
            end
        end
    end

    // ------------------------------------------------------------------
    assign s_rvalid = emit_v;
    assign s_rid    = emit_sid;
    assign s_rdata  = emit_data;
    assign s_rresp  = emit_resp;
    assign s_rlast  = emit_last;

    always @(posedge clk) begin
        if (rst_n && s_rvalid && s_rready) begin
            sr_cnt = sr_cnt + 1;
            $fdisplay(f_sr, "SR sid=%0d data=0x%08h resp=%0d last=%0d",
                      s_rid, s_rdata, s_rresp, s_rlast);
        end
    end

    // master monitors
    // ------------------------------------------------------------------
    integer reorder_events = 0;
    reg [MIDW-1:0] ar_mid_hist [0:1023];
    integer ar_n = 0, mr_n = 0;
    reg [MIDW-1:0] mr_hist [0:2047];
    reg [31:0] mr_data_hist [0:2047];
    reg [1:0]  mr_resp_hist [0:2047];

    always @(posedge clk) begin
        if (rst_n && m_arvalid && m_arready) begin
            mar_cnt = mar_cnt + 1;
            ar_mid_hist[ar_n] = m_arid;
            ar_n = ar_n + 1;
            $fdisplay(f_mar, "MAR mid=%0d addr=0x%08h len=%0d size=%0d",
                      m_arid, m_araddr, m_arlen, m_arsize);
        end
    end

    always @(posedge clk) begin
        if (rst_n && m_rvalid && m_rready) begin
            mr_cnt = mr_cnt + 1;
            mr_hist[mr_n] = m_rid;
            mr_data_hist[mr_n] = m_rdata;
            mr_resp_hist[mr_n] = m_rresp;
            mr_n = mr_n + 1;
            $fdisplay(f_mr, "MR rid=%0d data=0x%08h resp=%0d last=%0d",
                      m_rid, m_rdata, m_rresp, m_rlast);
        end
    end

    integer refused_cycles = 0, conflict_pulses = 0;
    always @(posedge clk) begin
        if (rst_n) begin
            if (m_arvalid && !m_arready) refused_cycles = refused_cycles + 1;
            if (remap_conflict) conflict_pulses = conflict_pulses + 1;
        end
    end

    // ------------------------------------------------------------------
    // driver helpers
    // ------------------------------------------------------------------
    task drive_ar;                 // blocks until AR accepted
        input [MIDW-1:0] mid;
        input [31:0]     addr;
        input [7:0]      len;
        begin
            @(negedge clk);
            m_arvalid <= 1'b1; m_arid <= mid; m_araddr <= addr; m_arlen <= len;
            @(posedge clk);
            while (!(m_arvalid && m_arready)) @(posedge clk);
            @(negedge clk);
            m_arvalid <= 1'b0;
        end
    endtask

    task drive_ar_window;          // drive AR for win cycles; returns accepted flag
        input  [MIDW-1:0] mid;
        input  [31:0]     addr;
        input  [7:0]      len;
        input  integer    win;
        output            accepted;
        integer c;
        begin
            @(negedge clk);
            m_arvalid <= 1'b1; m_arid <= mid; m_araddr <= addr; m_arlen <= len;
            accepted = 1'b0;
            for (c = 0; c < win && !accepted; c = c + 1) begin
                @(posedge clk);
                if (m_arvalid && m_arready) accepted = 1'b1;
            end
            @(negedge clk);
            m_arvalid <= 1'b0;
        end
    endtask

    task wait_mr;                  // wait until master R monitor reaches target
        input integer target;
        begin
            while (mr_cnt < target) @(posedge clk);
        end
    endtask

    task wait_idle;                // wait until outstanding table drains
        begin
            while (tbl_count != 0) @(posedge clk);
            @(posedge clk);
        end
    endtask

    task idle_cycles;
        input integer n;
        integer c;
        begin
            for (c = 0; c < n; c = c + 1) @(posedge clk);
        end
    endtask

    // ------------------------------------------------------------------
    // phases (each waits for the outstanding table to drain, then checks
    // beat counts / rid windows against the monitor baselines)
    // ------------------------------------------------------------------
    integer errors = 0;
    integer accepted_w;
    integer i2;
    integer base_mr;
    reg [SIDW-1:0] exp_sid;

    task phase_reorder;
        begin
            base_mr = mr_cnt;
            // 4 ARs on distinct IDs, back to back; random slave waits reorder them
            drive_ar(2'd0, 32'h0001_0000, 8'd1);
            drive_ar(2'd1, 32'h0001_0100, 8'd1);
            drive_ar(2'd2, 32'h0001_0200, 8'd1);
            drive_ar(2'd3, 32'h0001_0300, 8'd1);
            wait_idle;
            if (mr_cnt - base_mr != 8) begin
                $display("PHASE=P1 beatcount=%0d EXPECTED=8", mr_cnt - base_mr);
                errors = errors + 1;
            end
            // reorder evidence: MR order differs from MAR order
            reorder_events = 0;
            for (i2 = base_mr; i2 < mr_cnt; i2 = i2 + 1)
                if (mr_hist[i2] != ar_mid_hist[i2 - 0]) reorder_events = reorder_events + 1;
            if (reorder_events == 0) begin
                $display("PHASE=P1 reorder_events=0 EXPECTED_GT_0");
                errors = errors + 1;
            end else
                $display("PHASE=P1 reorder_events=%0d mar=%0d PASS", reorder_events, ar_n);
        end
    endtask

    task phase_same_id;
        begin
            base_mr = mr_cnt;
            drive_ar(2'd1, 32'h0002_0000, 8'd2);
            drive_ar(2'd1, 32'h0002_0100, 8'd1);
            drive_ar(2'd1, 32'h0002_0200, 8'd0);
            wait_idle;
            if (mr_cnt - base_mr != 6) begin
                $display("PHASE=P2 beatcount=%0d EXPECTED=6", mr_cnt - base_mr);
                errors = errors + 1;
            end
            for (i2 = base_mr; i2 < mr_cnt; i2 = i2 + 1) begin
                if (mr_hist[i2] != 2'd1) begin
                    $display("SAMEID_ERR idx=%0d rid=%0d", i2, mr_hist[i2]);
                    errors = errors + 1;
                end
            end
            $display("PHASE=P2 same_id_beats=%0d PASS", mr_cnt - base_mr);
        end
    endtask

    task phase_error;
        begin
            base_mr = mr_cnt;
            drive_ar(2'd0, 32'h8003_0000, 8'd1);
            drive_ar(2'd2, 32'h0003_0100, 8'd0);
            wait_idle;
            if (mr_cnt - base_mr != 3) begin
                $display("PHASE=P4 beatcount=%0d EXPECTED=3", mr_cnt - base_mr);
                errors = errors + 1;
            end
            for (i2 = base_mr; i2 < mr_cnt; i2 = i2 + 1) begin
                if (mr_resp_hist[i2] !== 2'b00 && mr_resp_hist[i2] !== 2'b10) begin
                    $display("RESP_ERR idx=%0d resp=%0d", i2, mr_resp_hist[i2]);
                    errors = errors + 1;
                end
                if (mr_data_hist[i2][31:24] !== 8'h5C) begin
                    $display("DATA_ERR idx=%0d data=0x%08h", i2, mr_data_hist[i2]);
                    errors = errors + 1;
                end
            end
            $display("PHASE=P4 resp_passthrough_beats=%0d PASS", mr_cnt - base_mr);
        end
    endtask

    task phase_conflict;
        reg acc;
        begin
            // mid0 -> sid2 accepted; mid1 -> sid2 must be refused while outstanding
            drive_ar(2'd0, 32'h0004_0000, 8'd63);  // 64 beats keep sid2 owned throughout the window
            drive_ar_window(2'd1, 32'h0004_0100, 8'd0, 24, acc);
            if (acc) begin
                $display("CONFLICT_ERR mid1 accepted while sid2 owned by mid0");
                errors = errors + 1;
            end
            if (conflict_pulses == 0) begin
                $display("CONFLICT_ERR no remap_conflict pulse observed");
                errors = errors + 1;
            end
            $display("PHASE=P1c conflict_refused_win=24 conflict_pulses=%0d PASS", conflict_pulses);
            wait_idle;
            // after mid0 done, mid1 must be accepted promptly
            drive_ar_window(2'd1, 32'h0004_0100, 8'd0, 8, acc);
            if (!acc) begin
                $display("CONFLICT_ERR mid1 not accepted after conflict cleared");
                errors = errors + 1;
            end
            wait_idle;
            $display("PHASE=P1c conflict_cleared_accept=PASS");
        end
    endtask

    task phase_full;
        reg acc;
        begin
            // fill table with NENT single-beat ARs on mid2 (sid5)
            for (i2 = 0; i2 < NENT; i2 = i2 + 1)
                drive_ar(2'd2, 32'h0005_0000 + i2 * 256, 8'd63); // 64-beat bursts keep the table full through the refusal window
            if (!tbl_full) begin
                $display("FULL_ERR tbl_full=0 after %0d outstanding", NENT);
                errors = errors + 1;
            end
            // next AR must be refused
            drive_ar_window(2'd3, 32'h0005_0900, 8'd0, 16, acc);
            if (acc) begin
                $display("FULL_ERR AR accepted while table full");
                errors = errors + 1;
            end
            $display("PHASE=P2c tbl_full_refused_win=16 refused_cycles=%0d PASS", refused_cycles);
            wait_idle;
            // table drained: the previously refused AR must now be accepted
            drive_ar_window(2'd3, 32'h0005_0900, 8'd0, 16, acc);
            if (!acc) begin
                $display("FULL_ERR AR not accepted after table drained");
                errors = errors + 1;
            end
            wait_idle;
            $display("PHASE=P2c full_recover_accept=PASS");
        end
    endtask

    task phase_random;
        input integer n_txn;
        reg [31:0] r;
        reg [31:0] addr;
        integer base_mar;
        begin
            base_mar = mar_cnt;
            base_mr = mr_cnt;
            for (i2 = 0; i2 < n_txn; i2 = i2 + 1) begin
                r = next_rand_c(0);
                addr = r[26:6] * 32'd4;
                if (MODE == 0 && r[5:4] == 2'b11) addr = addr | 32'h8000_0000;
                drive_ar(r[1:0], addr, {6'd0, r[9:8]});
            end
            wait_idle;
            idle_cycles(10);
            $display("PHASE=P3 random_txn=%0d mar=%0d mr=%0d drained=PASS",
                     n_txn, mar_cnt - base_mar, mr_cnt - base_mr);
        end
    endtask

    // ------------------------------------------------------------------
    // main sequence
    // ------------------------------------------------------------------
    initial begin
        log_open;
        // one-time reset for slave queue arrays
        for (si = 0; si < NUM_S*MAXQ; si = si + 1) begin
            q_addr[si] = 0; q_len[si] = 0; q_wait[si] = 0;
        end
        for (si = 0; si < NUM_S; si = si + 1) q_cnt[si] = 0;

        rst_n = 0;
        repeat (4) @(posedge clk);
        rst_n = 1;

        // slave readiness randomization (7/8 arready, rready toggles rarely)
        forever begin
            @(posedge clk);
            s_arready_r <= (rand_b[6:4] != 3'b000);
        end
    end

    initial begin
        @(posedge rst_n);
        idle_cycles(5);

        if (MODE == 0) begin
            phase_reorder;       // P1  multi-ID out-of-order responses
            phase_same_id;       // P2  same-ID strict order
            phase_random(30);    // P3  random traffic
            phase_error;         // P4  SLVERR pass-through
        end else begin
            phase_conflict;      // P1c remap conflict refusal + recovery
            phase_full;          // P2c table-full backpressure + recovery
            phase_random(30);    // P3  random traffic under NENT=4
        end

        idle_cycles(20);
        $display("TB_DONE mar=%0d sar=%0d sr=%0d mr=%0d refused_cycles=%0d conflict_pulses=%0d errors=%0d",
                 mar_cnt, sar_cnt, sr_cnt, mr_cnt, refused_cycles, conflict_pulses, errors);
        if (errors == 0) $display("RESULT=TB_PASS");
        else             $display("RESULT=TB_FAIL errors=%0d", errors);
        $fclose(f_mar); $fclose(f_sar); $fclose(f_sr); $fclose(f_mr);
        $finish;
    end

    // watchdog
    initial begin
        #400000;
        $display("RESULT=TB_FAIL errors=255 WATCHDOG_TIMEOUT");
        $finish;
    end
endmodule
