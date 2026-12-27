`timescale 1ns/1ps
// bad_resp_early_b.v —— 阴性对照：写响应提前给出，且 BRESP 恒为 OKAY
//
// 缺陷 1：W 一握手就拉高 BVALID，不检查 AW 是否已经握手（写响应时机错误）。
// 缺陷 2：BRESP 固定 2'b00（OKAY），未映射地址、只读地址、未对齐地址都报不出错。
// 读通道只为满足端口：恒 OKAY、rdata 为 0，不参与对照判据。
module bad_resp_early_b (
    input  wire        clk,
    input  wire        rst_n,

    input  wire [11:0] awaddr,
    input  wire        awvalid,
    output wire        awready,

    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    input  wire        wlast,
    input  wire        wvalid,
    output wire        wready,

    output wire [1:0]  bresp,
    output wire        bvalid,
    input  wire        bready,

    input  wire [11:0] araddr,
    input  wire        arvalid,
    output wire        arready,

    output wire [31:0] rdata,
    output wire [1:0]  rresp,
    output wire        rvalid,
    input  wire        rready
);

    reg bvalid_q;

    // 只关心写响应通道的缺陷；其余端口信号用 _unused 吸收，避免悬空告警
    wire _unused = &{1'b0, awaddr, awvalid, wdata, wstrb, wlast,
                     araddr, arvalid, rready};

    assign awready = ~bvalid_q;
    assign wready  = ~bvalid_q;

    assign bvalid = bvalid_q;
    assign bresp  = 2'b00;         // 缺陷 2：永远 OKAY

    assign arready = 1'b1;
    assign rvalid  = 1'b0;
    assign rdata   = 32'h0;
    assign rresp   = 2'b00;

    always @(posedge clk) begin
        if (!rst_n)
            bvalid_q <= 1'b0;
        else if (wvalid & wready)
            bvalid_q <= 1'b1;      // 缺陷 1：W 握手当拍就决定回 B，不等 AW
        else if (bvalid_q & bready)
            bvalid_q <= 1'b0;
    end

endmodule
