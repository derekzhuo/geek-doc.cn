// Synchronous FIFO, depth 8, 32-bit wide.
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
    logic [31:0] mem [8];
    logic [3:0]  head;
    logic [3:0]  tail;
    logic [3:0]  count;

    assign full  = (count == 4'd8);
    assign empty = (count == 4'd0);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            head  <= 4'h0;
            tail  <= 4'h0;
            count <= 4'h0;
        end else begin
            if (wr_en && !full) begin
                mem[tail[2:0]] <= wr_data;
                tail <= tail + 4'h1;
                if (!(rd_en && !empty)) count <= count + 4'h1;
            end
            if (rd_en && !empty) begin
                head <= head + 4'h1;
                if (!(wr_en && !full)) count <= count - 4'h1;
            end
        end
    end

    assign rd_data = mem[head[2:0]];
endmodule
