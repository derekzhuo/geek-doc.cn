// axi_burst_splitter.v — AXI4 full-width INCR burst splitter (R051)
//
// Contract (first version):
//   * Splits a master burst into serial sub-bursts limited by
//     MAXLEN+1 beats and by the 4 KiB page boundary; AxSIZE fixed at
//     4 B full width (no narrow transfers). Start address must be
//     4-byte aligned (AXI requires alignment to AxSIZE).
//   * One sub-burst outstanding per direction at a time (read FSM and
//     write FSM independent). AR/AW accepted only when the FSM is idle
//     and downstream is ready.
//   * Read: R beats pass through; m_rlast on the natural final beat of
//     the final segment. First non-OKAY RRESP ends the burst at that
//     beat (m_rlast=1, resp passed through); the rest of the current
//     sub-burst is drained silently and remaining segments are skipped.
//   * Write: W beats are re-grouped per segment with s_wlast at each
//     segment end; master's single B is aggregated after the last
//     segment's B: resp = first non-OKAY BRESP (or OKAY). A non-OKAY
//     B on a non-final segment stops issuing further segments; the
//     master's remaining W beats are drained without forwarding.
//   * IDs pass through unchanged (single ID domain).
`timescale 1ns/1ps

module axi_burst_splitter #(
    parameter MAXLEN = 15                  // max sub-burst beats - 1
) (
    input  wire        clk,
    input  wire        rst_n,

    // master side
    input  wire        m_arvalid,
    input  wire [2:0]  m_arid,
    input  wire [31:0] m_araddr,
    input  wire [7:0]  m_arlen,
    output wire        m_arready,
    output wire        m_rvalid,
    output wire [2:0]  m_rid,
    output wire [31:0] m_rdata,
    output wire [1:0]  m_rresp,
    output wire        m_rlast,
    input  wire        m_rready,

    input  wire        m_awvalid,
    input  wire [2:0]  m_awid,
    input  wire [31:0] m_awaddr,
    input  wire [7:0]  m_awlen,
    output wire        m_awready,
    input  wire        m_wvalid,
    input  wire [31:0] m_wdata,
    input  wire [3:0]  m_wstrb,
    input  wire        m_wlast,
    output wire        m_wready,
    output wire        m_bvalid,
    output wire [2:0]  m_bid,
    output wire [1:0]  m_bresp,
    input  wire        m_bready,

    // slave side
    output wire        s_arvalid,
    output wire [2:0]  s_arid,
    output wire [31:0] s_araddr,
    output wire [7:0]  s_arlen,
    input  wire        s_arready,
    input  wire        s_rvalid,
    input  wire [2:0]  s_rid,
    input  wire [31:0] s_rdata,
    input  wire [1:0]  s_rresp,
    input  wire        s_rlast,
    output wire        s_rready,

    output wire        s_awvalid,
    output wire [2:0]  s_awid,
    output wire [31:0] s_awaddr,
    output wire [7:0]  s_awlen,
    input  wire        s_awready,
    output wire        s_wvalid,
    output wire [31:0] s_wdata,
    output wire [3:0]  s_wstrb,
    output wire        s_wlast,
    input  wire        s_wready,
    input  wire        s_bvalid,
    input  wire [2:0]  s_bid,
    input  wire [1:0]  s_bresp,
    output wire        s_bready,

    // debug status
    output wire        rd_active,
    output wire        wr_active
);

    localparam [1:0] R_IDLE = 2'd0, R_SEG = 2'd1, R_DATA = 2'd2, R_DRAIN = 2'd3;
    localparam [2:0] W_IDLE = 3'd0, W_AW = 3'd1, W_WD = 3'd2, W_BWAIT = 3'd3,
                     W_DRAIN = 3'd4, W_BRESP = 3'd5;

    // ------------------------------------------------------------------
    // segment math: min(remaining, MAXLEN+1, beats to 4 KiB page end)
    // ------------------------------------------------------------------
    function [9:0] seg_len;
        input [31:0] addr;
        input [8:0]  remaining;
        reg  [11:0]  page_off;
        reg  [12:0]  page_bytes;
        reg  [10:0]  page_beats;
        reg  [9:0]   maxb;
        begin
            page_off   = addr[11:0];
            page_bytes = 13'h1000 - {1'b0, page_off};
            page_beats = page_bytes[12:2];
            maxb       = {2'b00, MAXLEN[7:0]} + 10'd1;
            if (remaining < maxb)       maxb = {2'b0, remaining};
            if (page_beats < maxb)      maxb = page_beats;
            seg_len = maxb;
        end
    endfunction

    // ------------------------------------------------------------------
    // read path
    // ------------------------------------------------------------------
    reg [1:0]  rstate;
    reg [2:0]  r_id;
    reg [31:0] r_addr;
    reg [8:0]  r_rem;        // beats not yet covered by issued segments
    reg [9:0]  r_seg;        // beats of the current segment
    reg [8:0]  r_beat;       // beats accepted in the current segment
    reg [8:0]  r_drain;      // beats left to drain after an error
    reg        r_last_seg;
    reg        r_err;

    wire [9:0] r_first_seg = seg_len(m_araddr, m_arlen + 9'd1);
    assign m_arready  = (rstate == R_IDLE) && s_arready;
    assign s_arvalid  = (rstate == R_IDLE && m_arvalid) || (rstate == R_SEG);
    // in R_IDLE the first sub-burst is issued straight from the master inputs
    // (the latched regs are updated by the same edge that completes the
    // handshake, so they would still read stale values)
    assign s_arid     = (rstate == R_IDLE) ? m_arid   : r_id;
    assign s_araddr   = (rstate == R_IDLE) ? m_araddr : r_addr;
    assign s_arlen    = (rstate == R_IDLE) ? r_first_seg[7:0] - 8'd1
                                           : r_seg[7:0] - 8'd1;

    wire r_fwd = (rstate == R_DATA);
    assign m_rvalid = s_rvalid && r_fwd;
    assign m_rid    = r_id;
    assign m_rdata  = s_rdata;
    assign m_rresp  = s_rresp;
    assign m_rlast  = s_rvalid && r_fwd &&
                      ((r_beat == r_seg - 10'd1) && r_last_seg || (s_rresp != 2'b00));
    assign s_rready = (rstate == R_DATA) ? m_rready :
                      (rstate == R_DRAIN) ? 1'b1 : 1'b0;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rstate <= R_IDLE;
            r_rem  <= 9'd0;
            r_seg  <= 10'd0;
            r_beat <= 9'd0;
            r_drain <= 9'd0;
            r_last_seg <= 1'b0;
            r_err  <= 1'b0;
            r_id   <= 3'd0;
            r_addr <= 32'd0;
        end else begin
            if (rstate == R_IDLE && m_arvalid && s_arready) begin
                r_id   <= m_arid;
                r_addr <= m_araddr;
                r_rem  <= m_arlen + 9'd1;
                r_seg  <= seg_len(m_araddr, m_arlen + 9'd1);
                r_last_seg <= (m_arlen + 9'd1) <= {1'b0, seg_len(m_araddr, m_arlen + 9'd1)};
                r_beat <= 9'd0;
                r_err  <= 1'b0;
                rstate <= R_DATA;      // sub-AR accepted in the same cycle
            end else if (rstate == R_SEG && s_arready) begin
                r_beat <= 9'd0;
                r_err  <= 1'b0;
                rstate <= R_DATA;
            end else if (rstate == R_DATA && s_rvalid && m_rready) begin
                r_beat <= r_beat + 9'd1;
                if (s_rresp != 2'b00) begin
                    // first error ends the burst at this beat
                    r_drain <= r_seg - 10'd1 - {1'b0, r_beat};  // beats left in this segment
                    rstate  <= (r_beat + 9'd1 == r_seg) ? R_IDLE : R_DRAIN;
                end else if (r_beat + 9'd1 == r_seg) begin
                    if (r_last_seg) begin
                        rstate <= R_IDLE;
                    end else begin
                        r_addr <= r_addr + {2'b00, r_seg, 2'b00};
                        r_rem  <= r_rem - r_seg[8:0];
                        r_seg  <= seg_len(r_addr + {2'b00, r_seg, 2'b00},
                                          r_rem - r_seg[8:0]);
                        r_last_seg <= (r_rem - r_seg[8:0])
                                      <= {1'b0, seg_len(r_addr + {2'b00, r_seg, 2'b00},
                                                        r_rem - r_seg[8:0])};
                        rstate <= R_SEG;
                    end
                end
            end else if (rstate == R_DRAIN && s_rvalid) begin
                if (r_drain == 9'd1 || r_drain == 9'd0) rstate <= R_IDLE;
                else r_drain <= r_drain - 9'd1;
            end
        end
    end

    assign rd_active = (rstate != R_IDLE);

    // ------------------------------------------------------------------
    // write path
    // ------------------------------------------------------------------
    reg [2:0]  wstate;
    reg [2:0]  w_id;
    reg [31:0] w_addr;
    reg [8:0]  w_rem;
    reg [9:0]  w_seg;
    reg [8:0]  w_beat;       // W beats forwarded in the current segment
    reg [8:0]  w_consumed;   // W beats consumed over the whole burst
    reg [8:0]  w_total;      // total W beats of the master burst
    reg [8:0]  w_drain;      // master W beats left to drain after error
    reg        w_last_seg;
    reg [1:0]  w_resp_acc;   // first non-OKAY BRESP (or OKAY)

    wire [9:0] w_first_seg = seg_len(m_awaddr, m_awlen + 9'd1);
    assign m_awready  = (wstate == W_IDLE) && s_awready;
    assign s_awvalid  = (wstate == W_IDLE && m_awvalid) || (wstate == W_AW);
    assign s_awid     = (wstate == W_IDLE) ? m_awid   : w_id;
    assign s_awaddr   = (wstate == W_IDLE) ? m_awaddr : w_addr;
    assign s_awlen    = (wstate == W_IDLE) ? w_first_seg[7:0] - 8'd1
                                           : w_seg[7:0] - 8'd1;

    assign m_wready   = (wstate == W_WD && s_wready) || (wstate == W_DRAIN);
    assign s_wvalid   = (wstate == W_WD) && m_wvalid;
    assign s_wdata    = m_wdata;
    assign s_wstrb    = m_wstrb;
    assign s_wlast    = (wstate == W_WD) && (w_beat == w_seg - 10'd1);
    assign s_bready   = (wstate == W_BWAIT) && m_bready;
    assign m_bvalid   = (wstate == W_BRESP);
    assign m_bid      = w_id;
    assign m_bresp    = w_resp_acc;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wstate <= W_IDLE;
            w_id   <= 3'd0;
            w_addr <= 32'd0;
            w_rem  <= 9'd0;
            w_seg  <= 10'd0;
            w_beat <= 9'd0;
            w_consumed <= 9'd0;
            w_drain <= 9'd0;
            w_last_seg <= 1'b0;
            w_resp_acc <= 2'b00;
        end else begin
            if (wstate == W_IDLE && m_awvalid && s_awready) begin
                w_id   <= m_awid;
                w_addr <= m_awaddr;
                w_total <= m_awlen + 9'd1;
                w_consumed <= 9'd0;
                w_rem  <= m_awlen + 9'd1;
                w_seg  <= seg_len(m_awaddr, m_awlen + 9'd1);
                w_last_seg <= (m_awlen + 9'd1) <= {1'b0, seg_len(m_awaddr, m_awlen + 9'd1)};
                w_beat <= 9'd0;
                w_resp_acc <= 2'b00;
                wstate <= W_WD;        // sub-AW accepted in the same cycle
            end else if (wstate == W_AW && s_awready) begin
                w_beat <= 9'd0;
                wstate <= W_WD;
            end else if (wstate == W_WD && m_wvalid && m_wready) begin
                w_beat <= w_beat + 9'd1;
                w_consumed <= w_consumed + 9'd1;
                if (w_beat + 9'd1 == w_seg) begin
                    wstate <= W_BWAIT;
                end
            end else if (wstate == W_BWAIT && s_bvalid && m_bready) begin
                if (w_resp_acc == 2'b00) w_resp_acc <= s_bresp;
                if (s_bresp != 2'b00) begin
                    // first error: stop issuing segments, drain master W beats
                    if (w_consumed == w_total) begin
                        wstate <= W_BRESP;      // nothing left to drain
                    end else begin
                        w_drain <= w_total - w_consumed;
                        wstate  <= W_DRAIN;
                    end
                end else if (w_last_seg) begin
                    wstate <= W_BRESP;
                end else begin
                    w_addr <= w_addr + {2'b00, w_seg, 2'b00};
                    w_rem  <= w_rem - w_seg[8:0];
                    w_seg  <= seg_len(w_addr + {2'b00, w_seg, 2'b00},
                                      w_rem - w_seg[8:0]);
                    w_last_seg <= (w_rem - w_seg[8:0])
                                  <= {1'b0, seg_len(w_addr + {2'b00, w_seg, 2'b00},
                                                    w_rem - w_seg[8:0])};
                    wstate <= W_AW;
                end
            end else if (wstate == W_DRAIN) begin
                if (m_wvalid) w_consumed <= w_consumed + 9'd1;
                if (w_consumed == w_total
                    || (m_wvalid && w_consumed + 9'd1 == w_total)) begin
                    wstate <= W_BRESP;
                end
            end else if (wstate == W_BRESP && m_bready) begin
                wstate <= W_IDLE;
            end
        end
    end

    assign wr_active = (wstate != W_IDLE);

endmodule
