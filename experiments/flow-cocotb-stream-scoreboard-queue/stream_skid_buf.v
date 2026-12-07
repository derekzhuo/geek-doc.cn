// 一拍输出寄存器加一拍 skid 缓冲的 valid/ready 流缓冲：
// 下游停顿时仍可吸收一笔输入，s_ready 仅在 skid 已满时拉低。
module stream_skid_buf #(
    parameter integer WIDTH = 8
) (
    input  wire             clk,
    input  wire             rst_n,
    input  wire             s_valid,
    output wire             s_ready,
    input  wire [WIDTH-1:0] s_data,
    output reg              m_valid,
    input  wire             m_ready,
    output reg  [WIDTH-1:0] m_data
);
    reg [WIDTH-1:0] skid_data;
    reg             skid_valid;

    wire fire_in  = s_valid && s_ready;
    wire fire_out = m_valid && m_ready;

    // skid 为空就还能再接一笔；满了必须等下游先取走
    assign s_ready = rst_n && !skid_valid;

    always @(posedge clk) begin
        if (!rst_n) begin
            m_valid    <= 1'b0;
            skid_valid <= 1'b0;
            m_data     <= {WIDTH{1'b0}};
            skid_data  <= {WIDTH{1'b0}};
        end else if (fire_out) begin
            if (skid_valid) begin
                // 下游取走输出寄存器，skid 项前移，本拍不可能同时有新输入
                m_data     <= skid_data;
                m_valid    <= 1'b1;
                skid_valid <= 1'b0;
            end else if (fire_in) begin
                m_data  <= s_data;
                m_valid <= 1'b1;
            end else begin
                m_valid <= 1'b0;
            end
        end else if (fire_in) begin
            if (m_valid) begin
                // 下游停顿且输出寄存器占用，新输入进 skid
                skid_data  <= s_data;
                skid_valid <= 1'b1;
            end else begin
                m_data  <= s_data;
                m_valid <= 1'b1;
            end
        end
    end
endmodule
