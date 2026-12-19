// 双时钟异步 FIFO 的读出口对照。
// OUT_REG=0：请求沿把读指针存入 raddr，随后由异步读存储体组合驱动 rdata。
// OUT_REG=1：在上述组合返回之后再加一级 rdata_reg，rvalid 相应延迟一拍。
// 两种实现的写侧、格雷码同步、满空判定和读指针更新完全相同。
`default_nettype none

module fifo_output_reg_variants #(
  parameter integer DATA_WIDTH = 8,
  parameter integer ADDR_WIDTH = 4,
  parameter integer OUT_REG = 0
) (
  input  wire                  wclk,
  input  wire                  wrst_n,
  input  wire                  winc,
  input  wire [DATA_WIDTH-1:0] wdata,
  output wire                  wfull,

  input  wire                  rclk,
  input  wire                  rrst_n,
  input  wire                  rinc,
  output wire [DATA_WIDTH-1:0] rdata,
  output wire                  rvalid,
  output wire                  rempty
);
  localparam integer DEPTH = 1 << ADDR_WIDTH;

  reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

  reg [ADDR_WIDTH:0] wbin, wgray, rbin, rgray;
  reg [ADDR_WIDTH:0] wgray_rsync1, wgray_rsync2;
  reg [ADDR_WIDTH:0] rgray_wsync1, rgray_wsync2;
  reg                wfull_r, rempty_r;

  reg [ADDR_WIDTH-1:0] raddr;
  reg                  req_d;
  reg                  req_dd;
  reg [DATA_WIDTH-1:0] rdata_reg;

  wire rd_accept = rinc & ~rempty_r;

  wire [ADDR_WIDTH:0] wbin_next = wbin + (winc & ~wfull_r);
  wire [ADDR_WIDTH:0] rbin_next = rbin + rd_accept;
  wire [ADDR_WIDTH:0] wgray_next = (wbin_next >> 1) ^ wbin_next;
  wire [ADDR_WIDTH:0] rgray_next = (rbin_next >> 1) ^ rbin_next;

  assign wfull  = wfull_r;
  assign rempty = rempty_r;

  // 请求沿记录本次请求的槽位。rbin 同一沿前进，因此不能直接拿新 rbin 寻址。
  // 异步读存储体在请求沿之后给出 mem[raddr]。
  always @(posedge rclk or negedge rrst_n) begin
    if (!rrst_n)
      raddr <= {ADDR_WIDTH{1'b0}};
    else if (rd_accept)
      raddr <= rbin[ADDR_WIDTH-1:0];
  end

  assign rdata  = (OUT_REG == 0) ? mem[raddr] : rdata_reg;
  assign rvalid = (OUT_REG == 0) ? req_d : req_dd;

  // 标准请求返回：V0 的 rvalid 比请求晚一拍；V1 再晚一拍。
  // 连续请求时 req_d 每拍为 1，因此额外寄存器不降低稳态吞吐。
  always @(posedge rclk or negedge rrst_n) begin
    if (!rrst_n) begin
      req_d     <= 1'b0;
      req_dd    <= 1'b0;
      rdata_reg <= {DATA_WIDTH{1'b0}};
    end else begin
      req_d  <= rd_accept;
      req_dd <= req_d;
      if (req_d)
        rdata_reg <= mem[raddr];
    end
  end

  always @(posedge wclk or negedge wrst_n) begin
    if (!wrst_n) begin
      wbin  <= {(ADDR_WIDTH+1){1'b0}};
      wgray <= {(ADDR_WIDTH+1){1'b0}};
    end else begin
      wbin  <= wbin_next;
      wgray <= wgray_next;
      if (winc && !wfull_r)
        mem[wbin[ADDR_WIDTH-1:0]] <= wdata;
    end
  end

  always @(posedge wclk or negedge wrst_n) begin
    if (!wrst_n)
      wfull_r <= 1'b0;
    else
      wfull_r <= (wgray_next == {~rgray_wsync2[ADDR_WIDTH:ADDR_WIDTH-1],
                                  rgray_wsync2[ADDR_WIDTH-2:0]});
  end

  always @(posedge wclk or negedge wrst_n) begin
    if (!wrst_n)
      {rgray_wsync2, rgray_wsync1} <= {(2*(ADDR_WIDTH+1)){1'b0}};
    else
      {rgray_wsync2, rgray_wsync1} <= {rgray_wsync1, rgray};
  end

  always @(posedge rclk or negedge rrst_n) begin
    if (!rrst_n) begin
      rbin  <= {(ADDR_WIDTH+1){1'b0}};
      rgray <= {(ADDR_WIDTH+1){1'b0}};
    end else begin
      rbin  <= rbin_next;
      rgray <= rgray_next;
    end
  end

  always @(posedge rclk or negedge rrst_n) begin
    if (!rrst_n)
      rempty_r <= 1'b1;
    else
      rempty_r <= (rgray_next == wgray_rsync2);
  end

  always @(posedge rclk or negedge rrst_n) begin
    if (!rrst_n)
      {wgray_rsync2, wgray_rsync1} <= {(2*(ADDR_WIDTH+1)){1'b0}};
    else
      {wgray_rsync2, wgray_rsync1} <= {wgray_rsync1, wgray};
  end

endmodule

`default_nettype wire
