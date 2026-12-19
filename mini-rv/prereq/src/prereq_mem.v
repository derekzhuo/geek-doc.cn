`default_nettype none

// 小型教学存储器：时钟沿写入，异步读出；不复位整个数组。
module prereq_mem #(
    parameter AW = 2,
    parameter DW = 8
) (
    input  wire          clk,
    input  wire          we,
    input  wire [AW-1:0] waddr,
    input  wire [AW-1:0] raddr,
    input  wire [DW-1:0] wdata,
    output reg  [DW-1:0] rdata
);
    localparam DEPTH = 1 << AW;
    reg [DW-1:0] mem [0:DEPTH-1];

    always @(posedge clk) begin
        if (we)
            mem[waddr] <= wdata;
    end

    always @(*) begin
        rdata = mem[raddr];
    end
endmodule

`default_nettype wire
