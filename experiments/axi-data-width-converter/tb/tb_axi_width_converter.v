`timescale 1ns/1ps
module tb;
    parameter M_BYTES = 4;
    parameter S_BYTES = 16;
    parameter ID_W    = 4;
    localparam MAXB   = (M_BYTES > S_BYTES) ? M_BYTES : S_BYTES;

    reg clk = 0;
    always #5 clk = ~clk;
    reg rst_n = 0;

    reg          m_awvalid = 0, m_wvalid = 0, m_bready = 0;
    reg  [31:0]  m_awaddr  = 0;
    reg  [7:0]   m_awlen   = 0;
    reg  [2:0]   m_awsize  = 0;
    reg  [1:0]   m_awburst = 0;
    reg  [ID_W-1:0] m_awid = 0, m_wid = 0;
    reg  [8*M_BYTES-1:0] m_wdata = 0;
    reg  [M_BYTES-1:0]   m_wstrb = 0;
    reg          m_wlast = 0;
    wire         m_awready, m_wready, m_bvalid;
    wire [1:0]   m_bresp;
    wire [ID_W-1:0] m_bid;

    reg          m_arvalid = 0, m_rready = 0;
    reg  [31:0]  m_araddr  = 0;
    reg  [7:0]   m_arlen   = 0;
    reg  [2:0]   m_arsize  = 0;
    reg  [1:0]   m_arburst = 0;
    reg  [ID_W-1:0] m_arid = 0;
    wire         m_arready, m_rvalid, m_rlast;
    wire [8*M_BYTES-1:0] m_rdata;
    wire [1:0]   m_rresp;
    wire [ID_W-1:0] m_rid;

    wire         s_awready, s_wready, s_bready, s_arready, s_rready;
    wire         s_awvalid, s_wvalid, s_wlast, s_arvalid, s_rvalid, s_rlast;
    wire [31:0]  s_awaddr, s_araddr;
    wire [7:0]   s_awlen, s_arlen;
    wire [2:0]   s_awsize, s_arsize;
    wire [1:0]   s_awburst, s_arburst;
    wire [ID_W-1:0] s_awid, s_wid, s_arid, s_rid;
    wire [8*S_BYTES-1:0] s_wdata, s_rdata;
    wire [S_BYTES-1:0]   s_wstrb;
    wire [1:0]   s_bresp, s_rresp;
    wire [ID_W-1:0] s_bid;

    axi_width_converter #(.M_BYTES(M_BYTES), .S_BYTES(S_BYTES), .ID_W(ID_W), .DEPTH(64)) dut (
        .clk(clk), .rst_n(rst_n),
        .m_awready(m_awready), .m_awvalid(m_awvalid), .m_awaddr(m_awaddr),
        .m_awlen(m_awlen), .m_awsize(m_awsize), .m_awburst(m_awburst), .m_awid(m_awid),
        .m_wready(m_wready), .m_wvalid(m_wvalid), .m_wdata(m_wdata),
        .m_wstrb(m_wstrb), .m_wlast(m_wlast), .m_wid(m_wid),
        .m_bready(m_bready), .m_bvalid(m_bvalid), .m_bresp(m_bresp), .m_bid(m_bid),
        .m_arready(m_arready), .m_arvalid(m_arvalid), .m_araddr(m_araddr),
        .m_arlen(m_arlen), .m_arsize(m_arsize), .m_arburst(m_arburst), .m_arid(m_arid),
        .m_rready(m_rready), .m_rvalid(m_rvalid), .m_rdata(m_rdata),
        .m_rresp(m_rresp), .m_rlast(m_rlast), .m_rid(m_rid),
        .s_awready(s_awready), .s_awvalid(s_awvalid), .s_awaddr(s_awaddr),
        .s_awlen(s_awlen), .s_awsize(s_awsize), .s_awburst(s_awburst), .s_awid(s_awid),
        .s_wready(s_wready), .s_wvalid(s_wvalid), .s_wdata(s_wdata),
        .s_wstrb(s_wstrb), .s_wlast(s_wlast), .s_wid(s_wid),
        .s_bready(s_bready), .s_bvalid(s_bvalid), .s_bresp(s_bresp), .s_bid(s_bid),
        .s_arready(s_arready), .s_arvalid(s_arvalid), .s_araddr(s_araddr),
        .s_arlen(s_arlen), .s_arsize(s_arsize), .s_arburst(s_arburst), .s_arid(s_arid),
        .s_rready(s_rready), .s_rvalid(s_rvalid), .s_rdata(s_rdata),
        .s_rresp(s_rresp), .s_rlast(s_rlast), .s_rid(s_rid)
    );

    // Pseudo-random backpressure (never permanently stalled)
    reg [15:0] lfsr = 16'hA5A5;
    always @(posedge clk) begin
        if (!rst_n) lfsr <= 16'hA5A5;
        else lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
    end
    assign s_awready = (lfsr[2:0] != 3'b000);
    assign s_wready  = (lfsr[4:2] != 3'b000);
    assign s_arready = (lfsr[6:4] != 3'b000);

    // Slave B response with a short random delay
    reg [ID_W-1:0] s_awid_q = 0, s_arid_q = 0;
    reg [3:0] b_wait = 0;
    reg       s_bvalid_r = 0;
    assign s_bvalid = s_bvalid_r;
    assign s_bresp  = 2'b00;
    assign s_bid    = s_awid_q;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin s_bvalid_r <= 0; b_wait <= 0; end
        else begin
            if (s_awvalid && s_awready) s_awid_q <= s_awid;
            if (s_wvalid && s_wready && s_wlast) b_wait <= 4'd2 + lfsr[1:0];
            else if (b_wait != 0) begin
                b_wait <= b_wait - 1;
                if (b_wait == 1) s_bvalid_r <= 1;
            end
            if (s_bvalid_r && s_bready) s_bvalid_r <= 0;
        end
    end

    // Slave read data supplier
    reg [8*S_BYTES-1:0] s_rdata_q [0:31];
    reg [7:0] s_arlen_q = 0;
    reg [5:0] s_rbeat_idx = 0;
    reg [5:0] s_rbeat_total = 0;
    reg       r_phase = 0;
    assign s_rvalid = r_phase && (lfsr[8:6] != 3'b000);
    assign s_rdata  = s_rdata_q[s_rbeat_idx[4:0]];
    assign s_rresp  = 2'b00;
    assign s_rlast  = (s_rbeat_idx == (s_rbeat_total - 1));
    assign s_rid    = s_arid_q;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_phase <= 0; s_rbeat_idx <= 0; s_rbeat_total <= 0;
            s_arlen_q <= 0; s_arid_q <= 0;
        end else begin
            if (s_arvalid && s_arready) begin
                s_arlen_q    <= s_arlen;
                s_arid_q     <= s_arid;
                s_rbeat_total <= s_arlen + 8'd1;
                s_rbeat_idx  <= 0;
                r_phase      <= 1;
            end else if (r_phase && s_rvalid && s_rready) begin
                if (s_rbeat_idx == (s_rbeat_total - 1)) r_phase <= 0;
                else s_rbeat_idx <= s_rbeat_idx + 1;
            end
        end
    end

    // Monitors: emit one canonical line per slave-side event for Python reference check
    integer fd_mon, fd_log;
    reg [31:0] mon_saw_addr = 0;
    reg [7:0]  mon_saw_len  = 0;
    reg [31:0] mon_sar_addr = 0;
    reg [7:0]  mon_sar_len  = 0;
    integer    mon_sw_cnt = 0, mon_sr_cnt = 0, mon_mr_cnt = 0, mon_sb_cnt = 0;

    always @(posedge clk) begin
        if (rst_n) begin
            if (s_awvalid && s_awready) begin
                mon_saw_addr <= s_awaddr;
                mon_saw_len  <= s_awlen;
                $fdisplay(fd_mon, "SAW addr=%08x len=%02x size=%01x burst=%01x",
                          s_awaddr, s_awlen, s_awsize, s_awburst);
            end
            if (s_wvalid && s_wready) begin
                $fdisplay(fd_mon, "SW addr=%08x data=%h strb=%h last=%x wid=%x",
                          dut.w_pop_addr, s_wdata, s_wstrb, s_wlast, s_wid);
                mon_sw_cnt <= mon_sw_cnt + 1;
            end
            if (s_bvalid && s_bready) begin
                $fdisplay(fd_mon, "SB bid=%x resp=%x", s_bid, s_bresp);
                mon_sb_cnt <= mon_sb_cnt + 1;
            end
            if (s_arvalid && s_arready) begin
                mon_sar_addr <= s_araddr;
                mon_sar_len  <= s_arlen;
                $fdisplay(fd_mon, "SAR addr=%08x len=%02x size=%01x burst=%01x",
                          s_araddr, s_arlen, s_arsize, s_arburst);
            end
            if (s_rvalid && s_rready) begin
                $fdisplay(fd_mon, "SR addr=%08x data=%h last=%x",
                          mon_sar_addr + s_rbeat_idx * S_BYTES,
                          s_rdata, s_rlast);
                mon_sr_cnt <= mon_sr_cnt + 1;
            end
            if (m_rvalid && m_rready) begin
                $fdisplay(fd_mon, "MR addr=%08x data=%h last=%x rid=%x", dut.r_pop_addr, m_rdata, m_rlast, m_rid);
                mon_mr_cnt <= mon_mr_cnt + 1;
            end
        end
    end

    integer fd_vec, rc, i;
    integer n_txn = 0;
    reg [8191:0] line;
    reg [7:0]  v_len, v_size;
    reg [31:0] v_addr;
    reg [3:0]  v_id;
    reg [255:0] v_data [0:31];
    reg [255:0] v_strb [0:31];
    reg [7:0]  op;
    integer gap;

    task automatic run_write;
        input [31:0] addr;
        input [7:0]  len;
        input [2:0]  size;
        input [3:0]  id;
        integer k;
        begin
            @(negedge clk);
            m_awvalid = 1; m_awaddr = addr; m_awlen = len;
            m_awsize = size; m_awburst = 2'b01; m_awid = id;
            @(posedge clk);
            while (!m_awready) @(posedge clk);
            @(negedge clk); m_awvalid = 0;
            for (k = 0; k <= len; k = k + 1) begin
                gap = lfsr[1:0];
                repeat (gap) @(negedge clk);
                m_wvalid = 1;
                m_wdata  = v_data[k][8*M_BYTES-1:0];
                m_wstrb  = v_strb[k][M_BYTES-1:0];
                m_wlast  = (k == len);
                m_wid    = id;
                @(posedge clk);
                while (!m_wready) @(posedge clk);
                @(negedge clk); m_wvalid = 0; m_wlast = 0;
            end
            m_bready = 1;
            @(posedge clk);
            while (!m_bvalid) @(posedge clk);
            @(negedge clk); m_bready = 0;
        end
    endtask

    task automatic run_read;
        input [31:0] addr;
        input [7:0]  len;
        input [2:0]  size;
        input [3:0]  id;
        integer k;
        begin
            for (k = 0; k < 32; k = k + 1)
                s_rdata_q[k] = v_data[k][8*S_BYTES-1:0];
            @(negedge clk);
            m_arvalid = 1; m_araddr = addr; m_arlen = len;
            m_arsize = size; m_arburst = 2'b01; m_arid = id;
            @(posedge clk);
            while (!m_arready) @(posedge clk);
            @(negedge clk); m_arvalid = 0;
            m_rready = 1;
            @(posedge clk);
            while (!(m_rvalid && m_rlast)) @(posedge clk);
            @(negedge clk); m_rready = 0;
        end
    endtask

    integer sim_cycles = 0;
    always @(posedge clk) if (rst_n) sim_cycles <= sim_cycles + 1;
    initial begin
        fd_mon = $fopen("results/slave_out.txt", "w");
        fd_log = $fopen("results/tb.log", "w");
        $fdisplay(fd_log, "M_BYTES=%0d S_BYTES=%0d DEPTH=64", M_BYTES, S_BYTES);
        rst_n = 0;
        repeat (8) @(posedge clk);
        rst_n = 1;
        fd_vec = $fopen("vectors/seq.vec", "r");
        if (fd_vec == 0) begin
            $display("ERROR cannot open vectors/seq.vec");
            $finish;
        end
        while (!$feof(fd_vec)) begin
            rc = $fgets(line, fd_vec);
            if (rc > 0) begin
                rc = $sscanf(line, "%c %h %d %d %d %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h",
                             op, v_addr, v_len, v_size, v_id,
                             v_data[0], v_data[1], v_data[2], v_data[3],
                             v_data[4], v_data[5], v_data[6], v_data[7],
                             v_data[8], v_data[9], v_data[10], v_data[11],
                             v_data[12], v_data[13], v_data[14], v_data[15],
                             v_data[16], v_data[17], v_data[18], v_data[19],
                             v_data[20], v_data[21], v_data[22], v_data[23],
                             v_data[24], v_data[25], v_data[26], v_data[27],
                             v_data[28], v_data[29], v_data[30], v_data[31],
                             v_strb[0], v_strb[1], v_strb[2], v_strb[3],
                             v_strb[4], v_strb[5], v_strb[6], v_strb[7],
                             v_strb[8], v_strb[9], v_strb[10], v_strb[11],
                             v_strb[12], v_strb[13], v_strb[14], v_strb[15],
                             v_strb[16], v_strb[17], v_strb[18], v_strb[19],
                             v_strb[20], v_strb[21], v_strb[22], v_strb[23],
                             v_strb[24], v_strb[25], v_strb[26], v_strb[27],
                             v_strb[28], v_strb[29], v_strb[30], v_strb[31]);
                if (rc >= 5 && (op == "W" || op == "R")) begin
                    n_txn = n_txn + 1;
                    if (op == "W") run_write(v_addr, v_len, v_size[2:0], v_id[3:0]);
                    else           run_read(v_addr, v_len, v_size[2:0], v_id[3:0]);
                end
            end
        end
        $fclose(fd_vec);
        repeat (30) @(posedge clk);
        $fdisplay(fd_log, "transactions=%0d sim_cycles=%0d sw_beats=%0d sb=%0d sr_beats=%0d mr_beats=%0d",
                  n_txn, sim_cycles, mon_sw_cnt, mon_sb_cnt, mon_sr_cnt, mon_mr_cnt);
        $fclose(fd_mon);
        $fclose(fd_log);
        $display("TB_DONE transactions=%0d sim_cycles=%0d", n_txn, sim_cycles);
        $finish;
    end
endmodule
