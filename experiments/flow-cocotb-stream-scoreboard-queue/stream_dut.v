// 测试顶层：默认就是 skid buffer 原样透传；FAULT_EN=1 时把第
// CORRUPT_INDEX 笔输出握手的数据按位取反，握手信号保持不变，
// 用来验证记分板能否在首处不一致立即报错。
module stream_dut #(
    parameter integer WIDTH = 8,
    parameter bit     FAULT_EN = 1'b0,
    parameter integer CORRUPT_INDEX = 7
) (
    input  wire             clk,
    input  wire             rst_n,
    input  wire             s_valid,
    output wire             s_ready,
    input  wire [WIDTH-1:0] s_data,
    output wire             m_valid,
    input  wire             m_ready,
    output wire [WIDTH-1:0] m_data
);
    wire [WIDTH-1:0] inner_data;
    wire             inner_valid;
    reg [31:0]       out_count;

    stream_skid_buf #(.WIDTH(WIDTH)) u_skid (
        .clk(clk), .rst_n(rst_n),
        .s_valid(s_valid), .s_ready(s_ready), .s_data(s_data),
        .m_valid(inner_valid), .m_ready(m_ready), .m_data(inner_data)
    );

    always @(posedge clk) begin
        if (!rst_n)
            out_count <= 32'd0;
        else if (inner_valid && m_ready)
            out_count <= out_count + 32'd1;
    end

    assign m_valid = inner_valid;
    assign m_data  = (FAULT_EN && inner_valid && m_ready
                      && out_count == CORRUPT_INDEX[31:0])
                   ? (inner_data ^ {WIDTH{1'b1}})
                   : inner_data;
endmodule
