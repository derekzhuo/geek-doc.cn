// Depth-8 synchronous FIFO with first-word-fall-through style read port.
module mod_fifo (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        wr_en,
    input  logic [31:0] wr_data,
    input  logic        rd_en,
    output logic [31:0] rd_data,
    output logic        full,
    output logic        empty
);
    logic [31:0] mem [0:7];
    logic [3:0]  count;
    logic [2:0]  wr_ptr;
    logic [2:0]  rd_ptr;

    assign full  = (count == 4'd8);
    assign empty = (count == 4'd0);
    assign rd_data = mem[rd_ptr];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count  <= 4'd0;
            wr_ptr <= 3'd0;
            rd_ptr <= 3'd0;
        end else begin
            if (wr_en && !full && rd_en && !empty) begin
                mem[wr_ptr] <= wr_data;
                wr_ptr <= wr_ptr + 1'd1;
                rd_ptr <= rd_ptr + 1'd1;
            end else if (wr_en && !full) begin
                mem[wr_ptr] <= wr_data;
                wr_ptr <= wr_ptr + 1'd1;
                count  <= count + 1'd1;
            end else if (rd_en && !empty) begin
                rd_ptr <= rd_ptr + 1'd1;
                count  <= count - 1'd1;
            end
        end
    end
endmodule
