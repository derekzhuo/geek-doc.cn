`timescale 1ns/1ps

module ring_pair #(
    parameter integer DEPTH = 10,
    parameter integer PTR_W = 4,
    parameter integer SEQ_W = 5
) (
    input  wire             clk,
    input  wire             rst_n,
    input  wire             wr_en,
    input  wire             rd_en,
    output reg  [PTR_W-1:0] wr_ptr,
    output reg  [SEQ_W-1:0] wr_seq,
    output reg  [PTR_W-1:0] rd_ptr,
    output reg  [SEQ_W-1:0] rd_seq
);
    always @(posedge clk) begin
        if (!rst_n) begin
            wr_ptr <= {PTR_W{1'b0}};
            wr_seq <= {SEQ_W{1'b0}};
            rd_ptr <= {PTR_W{1'b0}};
            rd_seq <= {SEQ_W{1'b0}};
        end else begin
            if (wr_en) begin
`ifdef BUG_PTR_RANGE
                if (wr_ptr == DEPTH-1)
                    wr_ptr <= DEPTH;
                else
                    wr_ptr <= wr_ptr + 1'b1;
`else
                if (wr_ptr == DEPTH-1)
                    wr_ptr <= {PTR_W{1'b0}};
                else
                    wr_ptr <= wr_ptr + 1'b1;
`endif
                wr_seq <= wr_seq + 1'b1;
            end
            if (rd_en) begin
                if (rd_ptr == DEPTH-1)
                    rd_ptr <= {PTR_W{1'b0}};
                else
                    rd_ptr <= rd_ptr + 1'b1;
                rd_seq <= rd_seq + 1'b1;
            end
        end
    end
endmodule
