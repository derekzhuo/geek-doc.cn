// axi_id_remap.v — AXI4 read-path ID remapper with outstanding table (R050)
//
// Contract (first version, read path only):
//   * s_arid = remap_map[m_arid]; AR is accepted only when the target slave-ID
//     has no outstanding transaction owned by a DIFFERENT master ID
//     (dynamic remap conflict -> refuse + remap_conflict pulse) and the
//     outstanding table is not full (tbl_full -> backpressure via m_arready).
//   * Same m_arid may keep issuing: per-sid count grows, owner unchanged,
//     responses for one slave ID come back in order, so the master keeps its
//     per-ID FIFO ordering.
//   * Different slave IDs may complete in any order downstream; each R beat
//     is routed back by the table owner with zero reordering delay.
//   * m_rdata/m_rresp/m_rlast pass through; s_rready = m_rready (no buffering).
//   * Defensive: s_rvalid with unknown s_rid (empty per-sid count) holds
//     s_rready low and raises bad_rid instead of routing garbage.
`timescale 1ns/1ps

module axi_id_remap #(
    parameter MIDW  = 2,                 // master ID width
    parameter SIDW  = 3,                 // slave (internal) ID width
    parameter NENT  = 8,                 // outstanding table capacity
    parameter MUTANT = 0                 // 1 = broken owner routing (negative control)
) (
    input  wire        clk,
    input  wire        rst_n,

    input  wire [4*SIDW-1:0] remap_map,  // NUM_M = 2**MIDW fixed at 4 entries
    output wire        err_static_map,   // two entries map to the same slave ID

    // master side (AR in / R out)
    input  wire        m_arvalid,
    input  wire [MIDW-1:0] m_arid,
    input  wire [31:0] m_araddr,
    input  wire [7:0]  m_arlen,
    input  wire [2:0]  m_arsize,
    output wire        m_arready,
    output wire        m_rvalid,
    output wire [MIDW-1:0] m_rid,
    output wire [31:0] m_rdata,
    output wire [1:0]  m_rresp,
    output wire        m_rlast,
    input  wire        m_rready,

    // slave side (AR out / R in)
    output wire        s_arvalid,
    output wire [SIDW-1:0] s_arid,
    output wire [31:0] s_araddr,
    output wire [7:0]  s_arlen,
    output wire [2:0]  s_arsize,
    input  wire        s_arready,
    input  wire        s_rvalid,
    input  wire [SIDW-1:0] s_rid,
    input  wire [31:0] s_rdata,
    input  wire [1:0]  s_rresp,
    input  wire        s_rlast,
    output wire        s_rready,

    // status / debug
    output wire [3:0]  tbl_count,
    output wire        tbl_full,
    output wire        remap_conflict,
    output wire        bad_rid
);

    localparam NUM_M = 4;
    localparam NUM_S = 1 << SIDW;
    localparam CW = 4;                    // count width (NENT <= 15)

    // ------------------------------------------------------------------
    // static remap collision: any two entries equal
    // ------------------------------------------------------------------
    reg any_dup;
    integer i, j;
    always @* begin
        any_dup = 1'b0;
        for (i = 0; i < NUM_M; i = i + 1)
            for (j = i + 1; j < NUM_M; j = j + 1)
                if (remap_map[i*SIDW +: SIDW] == remap_map[j*SIDW +: SIDW])
                    any_dup = 1'b1;
    end
    assign err_static_map = any_dup;

    // ------------------------------------------------------------------
    // outstanding table: per-slave-ID count + owner master ID
    // ------------------------------------------------------------------
    reg [CW-1:0]   cnt   [0:NUM_S-1];
    reg [MIDW-1:0] owner [0:NUM_S-1];
    reg [CW-1:0]   total;

    wire [MIDW-1:0] ar_mid  = m_arid;
    wire [SIDW-1:0] ar_sid  = remap_map[ar_mid*SIDW +: SIDW];

    wire tbl_full_o   = (total == NENT[CW-1:0]);
    wire dyn_conflict = (cnt[ar_sid] > 0) && (owner[ar_sid] != ar_mid);
    wire ar_gate      = tbl_full_o || dyn_conflict;

    // accept AR exactly when downstream accepts it (zero-latency forward)
    assign m_arready  = !ar_gate && s_arready;
    assign s_arvalid  = m_arvalid && !ar_gate;
    assign s_arid     = ar_sid;
    assign s_araddr   = m_araddr;
    assign s_arlen    = m_arlen;
    assign s_arsize   = m_arsize;

    // ------------------------------------------------------------------
    // R path: look up owner by s_rid, route back without reordering
    // ------------------------------------------------------------------
    wire        r_match = (cnt[s_rid] > {CW{1'b0}});
    wire        r_fire  = s_rvalid && r_match && m_rready;
    wire        r_done  = r_fire && s_rlast;   // entry freed only on RLAST

    generate
        if (MUTANT != 0) begin : g_mut
            // negative control: route by truncated slave ID instead of owner
            assign m_rid = s_rid[MIDW-1:0];
        end else begin : g_ok
            assign m_rid = owner[s_rid];
        end
    endgenerate
    assign m_rdata  = s_rdata;
    assign m_rresp  = s_rresp;
    assign m_rlast  = s_rlast;
    assign m_rvalid = s_rvalid && r_match;
    assign s_rready = m_rready && r_match;

    assign bad_rid  = s_rvalid && !r_match;

    // ------------------------------------------------------------------
    // table update (single writer block: an AR accept and an R completion
    // on the same slave ID in the same cycle must not race)
    // ------------------------------------------------------------------
    wire ar_accept = s_arvalid && !ar_gate && s_arready;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            total <= {CW{1'b0}};
        end else begin
            total <= total
                     + (ar_accept ? {{(CW-1){1'b0}}, 1'b1} : {(CW){1'b0}})
                     - (r_done    ? {{(CW-1){1'b0}}, 1'b1} : {(CW){1'b0}});
        end
    end

    integer k;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (k = 0; k < NUM_S; k = k + 1) begin
                cnt[k]   <= {CW{1'b0}};
                owner[k] <= {MIDW{1'b0}};
            end
        end else begin
            if (r_done && ar_accept && (s_rid == ar_sid)) begin
                // same slave ID accepted and completed in this cycle: net zero
                cnt[s_rid] <= cnt[s_rid];
            end else begin
                if (ar_accept) begin
                    cnt[ar_sid]   <= cnt[ar_sid] + {{(CW-1){1'b0}}, 1'b1};
                    owner[ar_sid] <= ar_mid;
                end
                if (r_done) begin
                    cnt[s_rid] <= cnt[s_rid] - {{(CW-1){1'b0}}, 1'b1};
                end
            end
        end
    end

    assign tbl_count     = total;
    assign tbl_full      = tbl_full_o;
    assign remap_conflict = m_arvalid && dyn_conflict && !tbl_full_o;

endmodule
