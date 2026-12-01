// 同步 FIFO：FWFT（首字直通）读口，valid = !empty，rd_en 弹出队首。
// 定义 INJECT_BUG 宏后，第 500 次弹出（序号 499）的读口改指下一项，
// 制造一笔确定性错序，供 DPI-C 记分板做阴性对照。
module sync_fifo #(
    parameter int WIDTH = 32,
    parameter int DEPTH = 16
) (
    input  logic             clk,
    input  logic             rst_n,
    input  logic             wr_en,
    input  logic [WIDTH-1:0] wr_data,
    output logic             full,
    input  logic             rd_en,
    output logic [WIDTH-1:0] rd_data,
    output logic             valid
);
    localparam int AW   = $clog2(DEPTH);
    localparam logic [AW-1:0] MASK = AW'(DEPTH - 1);

    logic [WIDTH-1:0] mem [DEPTH];
    logic [AW-1:0]    head;
    logic [AW-1:0]    tail;
    logic [AW:0]      count;

    logic do_wr;
    logic do_rd;

    assign do_wr = wr_en && !full;
    assign do_rd = rd_en && valid;
    assign full  = (count == DEPTH[AW:0]);
    assign valid = (count != '0);
`ifdef INJECT_BUG
    int rd_seen;
    // 错序注入：第 500 次弹出时读口跳到下一项，相邻两笔交换出场顺序
    assign rd_data = (rd_seen == 499) ? mem[(head + 1'b1) & MASK] : mem[head];
`else
    assign rd_data = mem[head];
`endif

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            head  <= '0;
            tail  <= '0;
            count <= '0;
`ifdef INJECT_BUG
            rd_seen <= 0;
`endif
        end else begin
            if (do_wr) begin
                mem[tail] <= wr_data;
                tail      <= (tail + 1'b1) & MASK;
            end
            if (do_rd) begin
                head <= (head + 1'b1) & MASK;
`ifdef INJECT_BUG
                rd_seen <= rd_seen + 1;
`endif
            end
            case ({do_wr, do_rd})
                2'b10:   count <= count + 1'b1;
                2'b01:   count <= count - 1'b1;
                default: count <= count;
            endcase
        end
    end
endmodule
