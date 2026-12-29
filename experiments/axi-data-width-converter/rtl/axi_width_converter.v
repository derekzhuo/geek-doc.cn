`timescale 1ns/1ps
// AXI4 data-width converter (write + read), narrow<->wide, byte-strobe exact.
// Assumes INCR bursts that do not cross a 4 KiB boundary, AxSIZE = log2(M_BYTES)
// on the master port and AxSIZE = log2(S_BYTES) on the slave port.
// Reads and writes are serialized (only one transaction active at a time).
module axi_width_converter #(
    parameter M_BYTES = 4,      // master port bytes/beat
    parameter S_BYTES = 16,     // slave port bytes/beat
    parameter ID_W    = 4,
    parameter DEPTH   = 64
)(
    input  wire                  clk,
    input  wire                  rst_n,

    // Master port (upstream)
    output wire                  m_awready,
    input  wire                  m_awvalid,
    input  wire [31:0]           m_awaddr,
    input  wire [7:0]            m_awlen,
    input  wire [2:0]            m_awsize,
    input  wire [1:0]            m_awburst,
    input  wire [ID_W-1:0]       m_awid,
    output wire                  m_wready,
    input  wire                  m_wvalid,
    input  wire [8*M_BYTES-1:0]  m_wdata,
    input  wire [M_BYTES-1:0]    m_wstrb,
    input  wire                  m_wlast,
    input  wire [ID_W-1:0]       m_wid,
    input  wire                  m_bready,
    output wire                  m_bvalid,
    output wire [1:0]            m_bresp,
    output wire [ID_W-1:0]       m_bid,

    output wire                  m_arready,
    input  wire                  m_arvalid,
    input  wire [31:0]           m_araddr,
    input  wire [7:0]            m_arlen,
    input  wire [2:0]            m_arsize,
    input  wire [1:0]            m_arburst,
    input  wire [ID_W-1:0]       m_arid,
    input  wire                  m_rready,
    output wire                  m_rvalid,
    output wire [8*M_BYTES-1:0]  m_rdata,
    output wire [1:0]            m_rresp,
    output wire                  m_rlast,
    output wire [ID_W-1:0]       m_rid,

    // Slave port (downstream)
    input  wire                  s_awready,
    output wire                  s_awvalid,
    output wire [31:0]           s_awaddr,
    output wire [7:0]            s_awlen,
    output wire [2:0]            s_awsize,
    output wire [1:0]            s_awburst,
    output wire [ID_W-1:0]       s_awid,
    input  wire                  s_wready,
    output wire                  s_wvalid,
    output wire [8*S_BYTES-1:0]  s_wdata,
    output wire [S_BYTES-1:0]    s_wstrb,
    output wire                  s_wlast,
    output wire [ID_W-1:0]       s_wid,
    output wire                  s_bready,
    input  wire                  s_bvalid,
    input  wire [1:0]            s_bresp,
    input  wire [ID_W-1:0]       s_bid,

    input  wire                  s_arready,
    output wire                  s_arvalid,
    output wire [31:0]           s_araddr,
    output wire [7:0]            s_arlen,
    output wire [2:0]            s_arsize,
    output wire [1:0]            s_arburst,
    output wire [ID_W-1:0]       s_arid,
    output wire                  s_rready,
    input  wire                  s_rvalid,
    input  wire [8*S_BYTES-1:0]  s_rdata,
    input  wire [1:0]            s_rresp,
    input  wire                  s_rlast,
    input  wire [ID_W-1:0]       s_rid
);
    localparam LOG_M = (M_BYTES == 1) ? 0 : (M_BYTES == 2) ? 1 : (M_BYTES == 4) ? 2 :
                       (M_BYTES == 8) ? 3 : (M_BYTES == 16) ? 4 : 5;
    localparam LOG_S = (S_BYTES == 1) ? 0 : (S_BYTES == 2) ? 1 : (S_BYTES == 4) ? 2 :
                       (S_BYTES == 8) ? 3 : (S_BYTES == 16) ? 4 : 5;
    localparam [2:0] ST_IDLE = 3'd0, ST_WA = 3'd1, ST_WD = 3'd2,
                     ST_WB  = 3'd3, ST_RA = 3'd4, ST_RD = 3'd5;

    reg [2:0]      st;
    reg [31:0]     w_cur_addr, r_s_cur_addr, r_ignore_addr;
    reg [31:0]     s_awaddr_q, s_araddr_q;
    reg [7:0]      s_awlen_q,  s_arlen_q;
    reg [ID_W-1:0] s_awid_q,   s_arid_q;
    reg            w_last_popped;

    // Address translation: translate the byte span of the INCR burst into
    // slave-side aligned beat count. Master bursts may not cross a 4 KiB page.
    wire [31:0] w_span     = (m_awlen + 16'd1) << LOG_M;
    wire [31:0] w_end      = m_awaddr + w_span - 32'd1;
    wire [7:0]  w_s_len    = (w_end >> LOG_S) - (m_awaddr >> LOG_S);
    wire [31:0] r_span     = (m_arlen + 16'd1) << LOG_M;
    wire [31:0] r_end      = m_araddr + r_span - 32'd1;
    wire [7:0]  r_s_len    = (r_end >> LOG_S) - (m_araddr >> LOG_S);

    assign m_awready = (st == ST_IDLE);
    assign m_arready = (st == ST_IDLE);

    assign s_awvalid = (st == ST_WA);
    assign s_awaddr  = s_awaddr_q;
    assign s_awlen   = s_awlen_q;
    assign s_awsize  = LOG_S[2:0];
    assign s_awburst = 2'b01;
    assign s_awid    = s_awid_q;

    assign s_arvalid = (st == ST_RA);
    assign s_araddr  = s_araddr_q;
    assign s_arlen   = s_arlen_q;
    assign s_arsize  = LOG_S[2:0];
    assign s_arburst = 2'b01;
    assign s_arid    = s_arid_q;

    // ---- Write byte-repack FIFO: master (M_BYTES) -> slave (S_BYTES) ----
    wire w_push_ready, w_pop_valid, w_pop_ready, w_pop_last;
    wire [8*S_BYTES-1:0] w_pop_data;
    wire [S_BYTES-1:0]   w_pop_strb;
    wire [31:0]          w_pop_addr;

    byte_width_fifo #(
        .PB(M_BYTES), .QB(S_BYTES), .AW(32), .DEPTH(DEPTH), .QB_LOG(LOG_S)
    ) u_wfifo (
        .clk(clk), .rst_n(rst_n), .flush(st == ST_IDLE),
        .push_valid(m_wvalid && (st == ST_WD)), .push_ready(w_push_ready),
        .push_data(m_wdata), .push_strb(m_wstrb),
        .push_addr(w_cur_addr), .push_ignore_below(32'h0), .push_last(m_wlast),
        .pop_valid(w_pop_valid), .pop_ready(w_pop_ready),
        .pop_data(w_pop_data), .pop_strb(w_pop_strb),
        .pop_last(w_pop_last), .pop_addr(w_pop_addr)
    );

    assign m_wready  = (st == ST_WD) && w_push_ready;
    assign s_wvalid  = (st == ST_WD) && w_pop_valid;
    assign w_pop_ready = s_wready;
    assign s_wdata   = w_pop_data;
    assign s_wstrb   = w_pop_strb;
    assign s_wlast   = w_pop_last;
    assign s_wid     = s_awid_q;

    // B channel only handed to master after the last slave W beat is accepted
    assign s_bready  = (st == ST_WB) && m_bready;
    assign m_bvalid  = (st == ST_WB) && s_bvalid;
    assign m_bresp   = s_bresp;
    assign m_bid     = s_bid;

    // ---- Read byte-repack FIFO: slave (S_BYTES) -> master (M_BYTES) ----
    wire r_push_ready, r_pop_valid, r_pop_ready, r_pop_last;
    wire [8*M_BYTES-1:0] r_pop_data;
    wire [M_BYTES-1:0]   r_pop_strb;
    wire [31:0]          r_pop_addr;

    byte_width_fifo #(
        .PB(S_BYTES), .QB(M_BYTES), .AW(32), .DEPTH(DEPTH), .QB_LOG(LOG_M)
    ) u_rfifo (
        .clk(clk), .rst_n(rst_n), .flush(st == ST_IDLE),
        .push_valid(s_rvalid && (st == ST_RD)), .push_ready(r_push_ready),
        .push_data(s_rdata), .push_strb({S_BYTES{1'b1}}),
        .push_addr(r_s_cur_addr), .push_ignore_below(r_ignore_addr), .push_last(s_rlast),
        .pop_valid(r_pop_valid), .pop_ready(r_pop_ready),
        .pop_data(r_pop_data), .pop_strb(r_pop_strb),
        .pop_last(r_pop_last), .pop_addr(r_pop_addr)
    );

    assign s_rready    = (st == ST_RD) && r_push_ready;
    assign m_rvalid    = (st == ST_RD) && r_pop_valid;
    assign r_pop_ready = m_rready;
    assign m_rdata     = r_pop_data;
    assign m_rresp     = 2'b00;
    assign m_rlast     = r_pop_last;
    assign m_rid       = s_arid_q;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st             <= ST_IDLE;
            w_cur_addr     <= 32'h0;
            r_s_cur_addr   <= 32'h0;
            r_ignore_addr  <= 32'h0;
            s_awaddr_q     <= 32'h0;
            s_araddr_q     <= 32'h0;
            s_awlen_q      <= 8'h0;
            s_arlen_q      <= 8'h0;
            s_awid_q       <= {ID_W{1'b0}};
            s_arid_q       <= {ID_W{1'b0}};
            w_last_popped  <= 1'b0;
        end else begin
            case (st)
                ST_IDLE: begin
                    if (m_awvalid) begin
                        s_awaddr_q <= {m_awaddr[31:LOG_S], {LOG_S{1'b0}}};
                        s_awlen_q  <= w_s_len;
                        s_awid_q   <= m_awid;
                        w_cur_addr <= m_awaddr;
                        st         <= ST_WA;
                    end else if (m_arvalid) begin
                        s_araddr_q    <= {m_araddr[31:LOG_S], {LOG_S{1'b0}}};
                        s_arlen_q     <= r_s_len;
                        s_arid_q      <= m_arid;
                        r_s_cur_addr  <= {m_araddr[31:LOG_S], {LOG_S{1'b0}}};
                        r_ignore_addr <= m_araddr;
                        st            <= ST_RA;
                    end
                end
                ST_WA: if (s_awready) st <= ST_WD;
                ST_WD: begin
                    if (m_wvalid && m_wready)
                        w_cur_addr <= w_cur_addr + M_BYTES;
                    if (s_wvalid && s_wready && s_wlast) begin
                        w_last_popped <= 1'b1;
                        st            <= ST_WB;
                    end
                end
                ST_WB: begin
                    if (m_bvalid && m_bready) begin
                        w_last_popped <= 1'b0;
                        st            <= ST_IDLE;
                    end
                end
                ST_RA: if (s_arready) st <= ST_RD;
                ST_RD: begin
                    if (s_rvalid && s_rready)
                        r_s_cur_addr <= r_s_cur_addr + S_BYTES;
                    if (m_rvalid && m_rready && m_rlast)
                        st <= ST_IDLE;
                end
                default: st <= ST_IDLE;
            endcase
        end
    end
endmodule
