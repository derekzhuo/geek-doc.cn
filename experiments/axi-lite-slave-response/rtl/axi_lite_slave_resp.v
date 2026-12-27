`timescale 1ns/1ps
// axi_lite_slave_resp.v —— AXI-Lite 从机响应生成模块（教学最小实现）
//
// 五通道：AW（写地址）、W（写数据）、B（写响应）、AR（读地址）、R（读数据）。
// 写通道：AW 与 W 独立到达、各自先缓存；两者都握手后才生成 BRESP 并在下一拍拉高 BVALID。
// 读通道：AR 握手当拍捕获译码结果，下一拍拉高 RVALID。
// 响应：OKAY=2'b00，SLVERR=2'b10，DECERR=2'b11（AXI4-Lite 不使用 EXOKAY）。
//
// 本地 12 位地址窗口（ADDR_W=12）：
//   0x000-0x03F  16 个 32 位读写寄存器（rw_reg[0..15]），字节写由 WSTRB 控制
//   0x040-0x07F  16 个 32 位只读寄存器，读回 0xA5A50000 + 序号；写返回 SLVERR
//   0x080-0xFFF  未映射空洞，读写均返回 DECERR
//   低 2 位非零的未对齐访问：优先返回 SLVERR（本从机按对齐违规处理，不落盘、不读数据）
//   WLAST 未置位的写拍：返回 SLVERR，且不写寄存器
// 错误响应时：写不落盘，读数据固定返回 0。
//
// 握手约定：
//   - VALID 输出（bvalid / rvalid）全部来自寄存器，不组合依赖 bready / rready；
//   - BVALID 拉高期间写侧 AWREADY / WREADY 保持为 0（outstanding = 1）；
//   - RVALID 拉高期间 ARREADY 为 0（outstanding = 1）。
module axi_lite_slave_resp #(
    parameter ADDR_W = 12
) (
    input  wire                  clk,
    input  wire                  rst_n,

    // 写地址通道
    input  wire [ADDR_W-1:0]     awaddr,
    input  wire                  awvalid,
    output wire                  awready,

    // 写数据通道
    input  wire [31:0]           wdata,
    input  wire [3:0]            wstrb,
    input  wire                  wlast,
    input  wire                  wvalid,
    output wire                  wready,

    // 写响应通道
    output wire [1:0]            bresp,
    output wire                  bvalid,
    input  wire                  bready,

    // 读地址通道
    input  wire [ADDR_W-1:0]     araddr,
    input  wire                  arvalid,
    output wire                  arready,

    // 读数据通道
    output wire [31:0]           rdata,
    output wire [1:0]            rresp,
    output wire                  rvalid,
    input  wire                  rready
);

    localparam [1:0] RESP_OKAY   = 2'b00;
    localparam [1:0] RESP_SLVERR = 2'b10;
    localparam [1:0] RESP_DECERR = 2'b11;

    // ---------- 译码：返回本次访问的响应码 ----------
    function [1:0] resp_of;
        input [ADDR_W-7:0] page;      // addr[ADDR_W-1:6]，64 字节一页
        input [1:0]        align;     // addr[1:0]
        input              is_write;
        input              last_ok;
        begin
            if (align != 2'b00)
                resp_of = RESP_SLVERR;                 // 未对齐：对齐违规 SLVERR
            else if (!last_ok)
                resp_of = RESP_SLVERR;                 // WLAST 未置位：单拍帧错误 SLVERR
            else if (page == {(ADDR_W-6){1'b0}})
                resp_of = RESP_OKAY;                   // 0x000-0x03F 读写寄存器
            else if (page == {{(ADDR_W-7){1'b0}}, 1'b1})
                resp_of = is_write ? RESP_SLVERR : RESP_OKAY;  // 0x040-0x07F 只读
            else
                resp_of = RESP_DECERR;                 // 0x080 起的未映射空洞
        end
    endfunction

    // ---------- 写通道状态 ----------
    reg                  aw_hold_q;   // AW 已握手、还在等 W
    reg [ADDR_W-1:0]     aw_addr_q;
    reg                  w_hold_q;    // W 已握手、还在等 AW
    reg [31:0]           w_data_q;
    reg [3:0]            w_strb_q;
    reg                  w_last_q;

    reg                  bvalid_q;
    reg [1:0]            bresp_q;

    reg [31:0]           rw_reg [0:15];   // 读写寄存器堆

    // ---------- 读通道状态 ----------
    reg                  rvalid_q;
    reg [31:0]           rdata_q;
    reg [1:0]            rresp_q;

    // ---------- 握手与译码（组合） ----------
    assign awready = ~aw_hold_q & ~bvalid_q;   // 尚未缓存地址、也没有待回写响应
    assign wready  = ~w_hold_q  & ~bvalid_q;   // 尚未缓存数据、也没有待回写响应

    wire aw_hs = awvalid & awready;
    wire w_hs  = wvalid  & wready;
    wire b_hs  = bvalid_q & bready;

    // 生效的地址/数据：已缓存的优先，否则取本拍输入
    wire [ADDR_W-1:0] eff_awaddr = aw_hold_q ? aw_addr_q : awaddr;
    wire [31:0]       eff_wdata  = w_hold_q  ? w_data_q  : wdata;
    wire [3:0]        eff_wstrb  = w_hold_q  ? w_strb_q  : wstrb;
    wire              eff_wlast  = w_hold_q  ? w_last_q  : wlast;

    wire wr_have_aw = aw_hold_q | aw_hs;
    wire wr_have_w  = w_hold_q  | w_hs;
    wire wr_done    = wr_have_aw & wr_have_w;          // 两个握手都齐了才算一笔写完成
    wire [1:0] wr_resp = resp_of(eff_awaddr[ADDR_W-1:6], eff_awaddr[1:0], 1'b1, eff_wlast);

    // 写通道：先存先到的一方，两边齐了当拍算 BRESP 并在下一拍给出 BVALID
    integer k;
    always @(posedge clk) begin
        if (!rst_n) begin
            aw_hold_q <= 1'b0;
            aw_addr_q <= {ADDR_W{1'b0}};
            w_hold_q  <= 1'b0;
            w_data_q  <= 32'h0;
            w_strb_q  <= 4'b0;
            w_last_q  <= 1'b0;
            bvalid_q  <= 1'b0;
            bresp_q   <= RESP_OKAY;
            for (k = 0; k < 16; k = k + 1)
                rw_reg[k] <= 32'h0;
        end else begin
            if (wr_done) begin
                // 第二只手也握上了：清缓存，BVALID 下一拍拉高（只拉一拍成功后由 B 握手清除）
                aw_hold_q <= 1'b0;
                w_hold_q  <= 1'b0;
                bvalid_q  <= 1'b1;
                bresp_q   <= wr_resp;
                if (wr_resp == RESP_OKAY) begin
                    for (k = 0; k < 4; k = k + 1)
                        if (eff_wstrb[k])
                            rw_reg[eff_awaddr[5:2]][8*k +: 8] <= eff_wdata[8*k +: 8];
                end
            end else begin
                if (aw_hs) begin
                    aw_hold_q <= 1'b1;
                    aw_addr_q <= awaddr;
                end
                if (w_hs) begin
                    w_hold_q <= 1'b1;
                    w_data_q <= wdata;
                    w_strb_q <= wstrb;
                    w_last_q <= wlast;
                end
            end
            if (b_hs) bvalid_q <= 1'b0;
        end
    end

    assign bvalid = bvalid_q;
    assign bresp  = bresp_q;

    // ---------- 读通道 ----------
    assign arready = ~rvalid_q;
    wire ar_hs = arvalid & arready;
    wire r_hs  = rvalid_q & rready;

    wire [1:0]  rd_resp    = resp_of(araddr[ADDR_W-1:6], araddr[1:0], 1'b0, 1'b1);
    wire [3:0]  rd_idx     = araddr[5:2];
    wire        rd_is_ro   = (araddr[ADDR_W-1:6] == {{(ADDR_W-7){1'b0}}, 1'b1});
    wire [31:0] rd_ro_data = {16'hA5A5, 12'h000, rd_idx};
    wire [31:0] rd_data    = (rd_resp != RESP_OKAY) ? 32'h0 :
                             (rd_is_ro ? rd_ro_data : rw_reg[rd_idx]);

    always @(posedge clk) begin
        if (!rst_n) begin
            rvalid_q <= 1'b0;
            rdata_q  <= 32'h0;
            rresp_q  <= RESP_OKAY;
        end else begin
            if (ar_hs) begin
                rvalid_q <= 1'b1;
                rdata_q  <= rd_data;
                rresp_q  <= rd_resp;
            end else if (r_hs) begin
                rvalid_q <= 1'b0;
            end
        end
    end

    assign rvalid = rvalid_q;
    assign rdata  = rdata_q;
    assign rresp  = rresp_q;

endmodule
