`timescale 1ns/1ps
// fault_slave_wrap.v —— 故障注入从机包装层（包住 R047 的 axi_lite_slave_resp）
//
// fault_mode：
//   2'd0 NORMAL ：直通，不注入任何故障（错误响应由从机地址窗口给出：SLVERR / DECERR）
//   2'd1 SLOW   ：请求通道反压 + 响应延迟
//                 - AWVALID / WVALID / ARVALID 各自被门控 REQ_DELAY 拍才送达从机，
//                   对应主机看到 AWREADY / WREADY / ARREADY 晚来 REQ_DELAY 拍；
//                 - 从机拉高的 BVALID / RVALID 被门控 RSP_DELAY 拍后才送到主机；
//   2'd2 DROP_B ：只丢写响应——从机内部照常拉高 bvalid 并保持，主机侧永远看不到 BVALID
//                 （bready 也被屏蔽，从机自己卡在等 B 握手），用于触发主机超时；
//   2'd3 DROP_R ：只丢读响应——主机侧永远看不到 RVALID，用于触发读超时。
//
// WLAST：AXI-Lite 没有 WLAST，R047 从机保留它做单拍帧检查，这里由外部（TB/SoC 顶层）
// 传入 m_wlast，正常恒接 1。
//
// 门控只作用于「主机可见的 valid/ready」，主机发出的 VALID 在等待期间保持不动，
// 与真实从机晚给 READY 的拍级效果一致。
module fault_slave_wrap #(
    parameter ADDR_W    = 12,
    parameter REQ_DELAY = 3,
    parameter RSP_DELAY = 4
) (
    input  wire                  clk,
    input  wire                  rst_n,
    input  wire [1:0]            fault_mode,

    // 主机侧 AW
    input  wire [ADDR_W-1:0]     m_awaddr,
    input  wire                  m_awvalid,
    output wire                  m_awready,
    // 主机侧 W
    input  wire [31:0]           m_wdata,
    input  wire [3:0]            m_wstrb,
    input  wire                  m_wlast,
    input  wire                  m_wvalid,
    output wire                  m_wready,
    // 主机侧 B
    output wire [1:0]            m_bresp,
    output wire                  m_bvalid,
    input  wire                  m_bready,
    // 主机侧 AR
    input  wire [ADDR_W-1:0]     m_araddr,
    input  wire                  m_arvalid,
    output wire                  m_arready,
    // 主机侧 R
    output wire [31:0]           m_rdata,
    output wire [1:0]            m_rresp,
    output wire                  m_rvalid,
    input  wire                  m_rready
);

    wire              s_awready;
    wire              s_wready;
    wire [1:0]        s_bresp;
    wire              s_bvalid, s_bready;
    wire              s_arready;
    wire [31:0]       s_rdata;
    wire [1:0]        s_rresp;
    wire              s_rvalid, s_rready;

    // ---------- 请求通道延迟门控（拉低 READY 式反压） ----------
    reg [7:0] aw_dly, w_dly, ar_dly;
    always @(posedge clk) begin
        if (!rst_n) begin
            aw_dly <= 8'd0; w_dly <= 8'd0; ar_dly <= 8'd0;
        end else begin
            if (!m_awvalid) aw_dly <= 8'd0; else if (aw_dly < REQ_DELAY) aw_dly <= aw_dly + 8'd1;
            if (!m_wvalid)  w_dly  <= 8'd0; else if (w_dly  < REQ_DELAY) w_dly  <= w_dly  + 8'd1;
            if (!m_arvalid) ar_dly <= 8'd0; else if (ar_dly < REQ_DELAY) ar_dly <= ar_dly + 8'd1;
        end
    end
    wire slow     = (fault_mode == 2'd1);
    wire allow_aw = ~slow | (aw_dly >= REQ_DELAY);
    wire allow_w  = ~slow | (w_dly  >= REQ_DELAY);
    wire allow_ar = ~slow | (ar_dly >= REQ_DELAY);

    // ---------- 响应通道延迟 / 丢弃门控 ----------
    reg [7:0] b_dly, r_dly;
    always @(posedge clk) begin
        if (!rst_n) begin
            b_dly <= 8'd0; r_dly <= 8'd0;
        end else begin
            if (!s_bvalid) b_dly <= 8'd0; else if (b_dly < RSP_DELAY) b_dly <= b_dly + 8'd1;
            if (!s_rvalid) r_dly <= 8'd0; else if (r_dly < RSP_DELAY) r_dly <= r_dly + 8'd1;
        end
    end
    wire allow_b = (~slow | (b_dly >= RSP_DELAY)) & (fault_mode != 2'd2);
    wire allow_r = (~slow | (r_dly >= RSP_DELAY)) & (fault_mode != 2'd3);

    wire s_awvalid_i = m_awvalid & allow_aw;
    wire s_wvalid_i  = m_wvalid  & allow_w;
    wire s_arvalid_i = m_arvalid & allow_ar;

    assign m_awready = s_awready & allow_aw;
    assign m_wready  = s_wready  & allow_w;
    assign m_arready = s_arready & allow_ar;

    assign m_bvalid = s_bvalid & allow_b;
    assign s_bready = m_bready & allow_b & (fault_mode != 2'd2);
    assign m_bresp  = s_bresp;

    assign m_rvalid = s_rvalid & allow_r;
    assign s_rready = m_rready & allow_r & (fault_mode != 2'd3);
    assign m_rdata  = s_rdata;
    assign m_rresp  = s_rresp;

    axi_lite_slave_resp #(.ADDR_W(ADDR_W)) u_slave (
        .clk     (clk),
        .rst_n   (rst_n),
        .awaddr  (m_awaddr),
        .awvalid (s_awvalid_i),
        .awready (s_awready),
        .wdata   (m_wdata),
        .wstrb   (m_wstrb),
        .wlast   (m_wlast),
        .wvalid  (s_wvalid_i),
        .wready  (s_wready),
        .bresp   (s_bresp),
        .bvalid  (s_bvalid),
        .bready  (s_bready),
        .araddr  (m_araddr),
        .arvalid (s_arvalid_i),
        .arready (s_arready),
        .rdata   (s_rdata),
        .rresp   (s_rresp),
        .rvalid  (s_rvalid),
        .rready  (s_rready)
    );

endmodule
