`timescale 1ns/1ps
// axi_lite_master_req.v —— AXI-Lite 主机发起模块（教学最小实现）
//
// 一次只发起一笔读或写（outstanding = 1）：
//   - 命令握手（cmd_valid & cmd_ready）后锁存命令，按写/读进入请求阶段；
//   - 写：同时拉起 AWVALID 与 WVALID，各自握手后撤下，两者都握手才进入等 B；
//   - 读：拉起 ARVALID，握手后撤下，进入等 R；
//   - B/R 响应握手：把 BRESP/RRESP 原样放进 resp_code，读数据放进 resp_rdata，
//     给出单拍 resp_valid；错误响应不在这里改写，由上层按 resp_code 决定重试或上报；
//   - 超时：进入等 B / 等 R 之后，连续 TIMEOUT_CYCLES 个时钟沿都没看到 VALID，
//     就在第 TIMEOUT_CYCLES 个沿放弃本笔，给出 resp_valid + resp_timeout，回到空闲；
//     超时后不再拉起 bready/rready，晚到的响应不会被误当成下一笔的结果；
//   - resp_allow 为主机侧反压开关：拉低时 BREADY/RREADY 保持 0；VALID 已经到达时
//     不记超时（等多久由主机自己决定），VALID 未到才继续计超时拍数。
//
// 响应码：OKAY=2'b00，SLVERR=2'b10，DECERR=2'b11（AXI-Lite 没有 EXOKAY）。
module axi_lite_master_req #(
    parameter ADDR_W         = 12,
    parameter TIMEOUT_CYCLES = 16
) (
    input  wire                  clk,
    input  wire                  rst_n,

    // 命令口
    input  wire                  cmd_valid,
    input  wire                  cmd_write,
    input  wire [ADDR_W-1:0]     cmd_addr,
    input  wire [31:0]           cmd_wdata,
    input  wire [3:0]            cmd_wstrb,
    output wire                  cmd_ready,
    input  wire                  resp_allow,

    // 结果口
    output reg                   resp_valid,
    output reg  [1:0]            resp_code,
    output reg  [31:0]           resp_rdata,
    output reg                   resp_timeout,
    output wire                  busy,

    // 写地址通道 AW
    output reg  [ADDR_W-1:0]     m_awaddr,
    output reg                   m_awvalid,
    input  wire                  m_awready,

    // 写数据通道 W
    output reg  [31:0]           m_wdata,
    output reg  [3:0]            m_wstrb,
    output reg                   m_wvalid,
    input  wire                  m_wready,

    // 写响应通道 B
    input  wire [1:0]            m_bresp,
    input  wire                  m_bvalid,
    output wire                  m_bready,

    // 读地址通道 AR
    output reg  [ADDR_W-1:0]     m_araddr,
    output reg                   m_arvalid,
    input  wire                  m_arready,

    // 读数据通道 R
    input  wire [31:0]           m_rdata,
    input  wire [1:0]            m_rresp,
    input  wire                  m_rvalid,
    output wire                  m_rready
);

    localparam [2:0] ST_IDLE    = 3'd0;
    localparam [2:0] ST_WR_REQ  = 3'd1;
    localparam [2:0] ST_WR_RESP = 3'd2;
    localparam [2:0] ST_RD_REQ  = 3'd3;
    localparam [2:0] ST_RD_RESP = 3'd4;

    localparam [1:0] RESP_OKAY = 2'b00;

    reg [2:0]  state;
    reg        aw_sent;      // 本笔 AW 已握手
    reg        w_sent;       // 本笔 W 已握手
    reg [15:0] to_cnt;       // 等响应且 VALID 未到时的连续拍数

    assign cmd_ready = (state == ST_IDLE);
    assign busy      = (state != ST_IDLE);

    assign m_bready = (state == ST_WR_RESP) & resp_allow;
    assign m_rready = (state == ST_RD_RESP) & resp_allow;

    wire aw_hs = m_awvalid & m_awready;
    wire w_hs  = m_wvalid  & m_wready;
    wire ar_hs = m_arvalid & m_arready;

    always @(posedge clk) begin
        if (!rst_n) begin
            state        <= ST_IDLE;
            aw_sent      <= 1'b0;
            w_sent       <= 1'b0;
            to_cnt       <= 16'd0;
            m_awvalid    <= 1'b0;
            m_wvalid     <= 1'b0;
            m_arvalid    <= 1'b0;
            m_awaddr     <= {ADDR_W{1'b0}};
            m_wdata      <= 32'h0;
            m_wstrb      <= 4'h0;
            m_araddr     <= {ADDR_W{1'b0}};
            resp_valid   <= 1'b0;
            resp_code    <= RESP_OKAY;
            resp_rdata   <= 32'h0;
            resp_timeout <= 1'b0;
        end else begin
            resp_valid <= 1'b0;          // 结果脉冲只拉一拍

            case (state)
                ST_IDLE: begin
                    if (cmd_valid) begin
                        resp_timeout <= 1'b0;
                        resp_code    <= RESP_OKAY;
                        resp_rdata   <= 32'h0;
                        if (cmd_write) begin
                            m_awaddr  <= cmd_addr;
                            m_awvalid <= 1'b1;
                            m_wdata   <= cmd_wdata;
                            m_wstrb   <= cmd_wstrb;
                            m_wvalid  <= 1'b1;
                            aw_sent   <= 1'b0;
                            w_sent    <= 1'b0;
                            state     <= ST_WR_REQ;
                        end else begin
                            m_araddr  <= cmd_addr;
                            m_arvalid <= 1'b1;
                            state     <= ST_RD_REQ;
                        end
                    end
                end

                ST_WR_REQ: begin
                    if (aw_hs) begin
                        m_awvalid <= 1'b0;
                        aw_sent   <= 1'b1;
                    end
                    if (w_hs) begin
                        m_wvalid <= 1'b0;
                        w_sent   <= 1'b1;
                    end
                    if ((aw_sent | aw_hs) & (w_sent | w_hs)) begin
                        to_cnt <= 16'd0;          // 两只手都握上，开始等 B
                        state  <= ST_WR_RESP;
                    end
                end

                ST_WR_RESP: begin
                    if (m_bvalid) begin
                        if (resp_allow) begin
                            resp_valid <= 1'b1;
                            resp_code  <= m_bresp;
                            resp_rdata <= 32'h0;
                            state      <= ST_IDLE;
                        end
                        // VALID 已到、resp_allow=0：原地等，不计超时
                    end else if (to_cnt == (TIMEOUT_CYCLES - 1)) begin
                        resp_valid   <= 1'b1;
                        resp_timeout <= 1'b1;
                        resp_code    <= RESP_OKAY;
                        resp_rdata   <= 32'h0;
                        state        <= ST_IDLE;
                    end else begin
                        to_cnt <= to_cnt + 16'd1;
                    end
                end

                ST_RD_REQ: begin
                    if (ar_hs) begin
                        m_arvalid <= 1'b0;
                        to_cnt    <= 16'd0;           // AR 握上，开始等 R
                        state     <= ST_RD_RESP;
                    end
                end

                ST_RD_RESP: begin
                    if (m_rvalid) begin
                        if (resp_allow) begin
                            resp_valid <= 1'b1;
                            resp_code  <= m_rresp;
                            resp_rdata <= m_rdata;
                            state      <= ST_IDLE;
                        end
                    end else if (to_cnt == (TIMEOUT_CYCLES - 1)) begin
                        resp_valid   <= 1'b1;
                        resp_timeout <= 1'b1;
                        resp_code    <= RESP_OKAY;
                        resp_rdata   <= 32'h0;
                        state        <= ST_IDLE;
                    end else begin
                        to_cnt <= to_cnt + 16'd1;
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
