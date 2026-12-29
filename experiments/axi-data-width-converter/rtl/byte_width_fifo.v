`timescale 1ns/1ps
// Byte-stream repack FIFO shared by the AXI width converter write/read datapaths.
// Push side accepts PB bytes per beat with per-byte address and validity mask;
// every byte of the burst span enters the FIFO with a valid bit (strobed or
// not) so empty windows are still emitted with strobe=0; bytes below
// push_ignore_below are dropped before entering the FIFO.
// Pop side assembles up to QB bytes sharing one QB-sized aligned window (also
// clamped to a 4 KiB page) into one output beat with regenerated strobe/last.
module byte_width_fifo #(
    parameter PB     = 4,
    parameter QB     = 16,
    parameter AW     = 32,
    parameter DEPTH  = 64,
    parameter QB_LOG = 4
)(
    input  wire            clk,
    input  wire            rst_n,
    input  wire            flush,
    input  wire            push_valid,
    output wire            push_ready,
    input  wire [8*PB-1:0] push_data,
    input  wire [PB-1:0]   push_strb,
    input  wire [AW-1:0]   push_addr,
    input  wire [AW-1:0]   push_ignore_below,
    input  wire            push_last,
    output wire            pop_valid,
    input  wire            pop_ready,
    output wire [8*QB-1:0] pop_data,
    output wire [QB-1:0]   pop_strb,
    output wire            pop_last,
    output wire [AW-1:0]   pop_addr
);
    localparam [AW-1:0] PAGE_SIZE = 32'h0000_1000;

    reg [7:0]    mem_data [0:DEPTH-1];
    reg [AW-1:0] mem_addr [0:DEPTH-1];
    reg          mem_valid [0:DEPTH-1];
    reg [7:0]    wr_ptr, rd_ptr;
    reg [7:0]    cnt;
    reg          push_done;

    assign push_ready = !push_done && ((cnt + PB) <= DEPTH);

    wire [AW-1:0] first_addr = mem_addr[rd_ptr];
    wire [AW-1:0] qb_base    = {first_addr[AW-1:QB_LOG], {QB_LOG{1'b0}}};
    wire [AW-1:0] page_base  = {first_addr[AW-1:12], {12{1'b0}}};
    wire [AW-1:0] win_next   = qb_base + QB;
    wire [AW-1:0] page_next  = page_base + PAGE_SIZE;
    wire [AW-1:0] limit      = (win_next < page_next) ? win_next : page_next;

    integer k;
    integer ii;
    integer lane;
    reg [7:0] n_bytes;
    reg [QB-1:0] comb_strb;
    reg [8*QB-1:0] comb_data;

    always @* begin
        comb_strb = {QB{1'b0}};
        comb_data = {8*QB{1'b0}};
        n_bytes   = 8'd0;
        lane      = 0;
        for (k = 0; k < QB; k = k + 1) begin
            ii = (rd_ptr + k) & (DEPTH - 1);
            if (k < cnt) begin
                if ((mem_addr[ii] < limit) && (mem_addr[ii] >= qb_base)) begin
                    lane = mem_addr[ii] - qb_base;
                    if (mem_valid[ii]) begin
                        comb_strb[lane] = 1'b1;
                        comb_data[8*lane +: 8] = mem_data[ii];
                    end
                    n_bytes = k + 1;
                end
            end
        end
    end

    wire [7:0] last_idx   = (rd_ptr + cnt - 8'd1) & (DEPTH - 1);
    wire any_beyond = (cnt != 0) && (mem_addr[last_idx] >= limit);
    assign pop_valid = (cnt != 0) && (push_done || any_beyond || (n_bytes == QB));
    assign pop_data  = comb_data;
    assign pop_strb  = comb_strb;
    assign pop_addr  = qb_base;
    assign pop_last  = pop_valid && push_done && ((cnt - n_bytes) == 0);

    integer j;
    integer wi;
    integer pushed;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr    <= 0;
            rd_ptr    <= 0;
            cnt       <= 0;
            push_done <= 0;
        end else if (flush) begin
            wr_ptr    <= 0;
            rd_ptr    <= 0;
            cnt       <= 0;
            push_done <= 0;
        end else begin
            pushed = 0;
            if (push_valid && push_ready) begin
                wi = wr_ptr;
                for (j = 0; j < PB; j = j + 1) begin
                    if ((push_addr + j) >= push_ignore_below) begin
                        mem_data[wi & (DEPTH-1)]  <= push_data[8*j +: 8];
                        mem_addr[wi & (DEPTH-1)]  <= push_addr + j;
                        mem_valid[wi & (DEPTH-1)] <= push_strb[j];
                        wi = wi + 1;
                        pushed = pushed + 1;
                    end
                end
                wr_ptr <= wi & (DEPTH-1);
                if (push_last) push_done <= 1'b1;
            end
            if (pop_valid && pop_ready) begin
                rd_ptr <= (rd_ptr + n_bytes) & (DEPTH-1);
            end
            cnt <= cnt - ((pop_valid && pop_ready) ? n_bytes : 8'd0) + pushed;
        end
    end
endmodule
