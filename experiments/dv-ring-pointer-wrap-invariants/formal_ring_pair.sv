module formal_ring_pair (
    input wire clk,
    input wire rst_n,
    input wire wr_en,
    input wire rd_en
);
    localparam integer DEPTH = 10;
    localparam integer PTR_W = 4;
    localparam integer SEQ_W = 5;

    wire [PTR_W-1:0] wr_ptr;
    wire [SEQ_W-1:0] wr_seq;
    wire [PTR_W-1:0] rd_ptr;
    wire [SEQ_W-1:0] rd_seq;

    reg [SEQ_W-1:0] prev_wr_seq;
    reg [SEQ_W-1:0] prev_rd_seq;
    reg prev_rst_n;
    wire [SEQ_W-1:0] wr_seq_delta = wr_seq - prev_wr_seq;
    wire [SEQ_W-1:0] rd_seq_delta = rd_seq - prev_rd_seq;

    ring_pair #(
        .DEPTH(DEPTH), .PTR_W(PTR_W), .SEQ_W(SEQ_W)
    ) dut (
        .clk(clk), .rst_n(rst_n), .wr_en(wr_en), .rd_en(rd_en),
        .wr_ptr(wr_ptr), .wr_seq(wr_seq),
        .rd_ptr(rd_ptr), .rd_seq(rd_seq)
    );

    always @(posedge clk) begin
        prev_wr_seq <= wr_seq;
        prev_rd_seq <= rd_seq;
        prev_rst_n <= rst_n;
        if (prev_rst_n) begin
            assert_wr_mod_step: assert (wr_seq_delta <= 1'b1);
            assert_rd_mod_step: assert (rd_seq_delta <= 1'b1);
        end
    end

    always @* begin
        assert_wr_ptr_range: assert (wr_ptr < DEPTH);
        assert_rd_ptr_range: assert (rd_ptr < DEPTH);
    end
endmodule
