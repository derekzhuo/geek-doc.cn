// 测试平台：同一份 xorshift32 激励经一级流水 DUT 后送 DPI-C 参考模型。
// 唯一变量是跨 DPI 边界的调用粒度：PER=逐笔调用，BATCH=按 block 攒批调用。
// 全部时序收敛到 negedge 单个 always 过程，适配周期级仿真器（--no-timing）。
module tb_top;
  import "DPI-C" context function void dpi_set_inject(input int id);
  import "DPI-C" context function void dpi_per_item(input int item_id, input int data);
  import "DPI-C" context function void dpi_score_block(input int n,
                                                        input int ids[],
                                                        input int vals[]);
  import "DPI-C" context function longint dpi_get_checksum();
  import "DPI-C" context function int dpi_get_calls();
  import "DPI-C" context function int dpi_get_items();
  import "DPI-C" context function int dpi_get_mismatches();
  import "DPI-C" context function int dpi_get_first_bad();

  logic        clk  /* verilator public */;
  logic        rst_n = 0;
  logic        done /* verilator public */ = 0;
  logic        in_valid;
  logic [31:0] in_data;
  logic        out_valid;
  logic [31:0] out_data;

  stream_delay #(.WIDTH(32)) dut (
    .clk(clk), .rst_n(rst_n),
    .in_valid(in_valid), .in_data(in_data),
    .out_valid(out_valid), .out_data(out_data)
  );

  int    txns   = 2000003;
  int    block  = 256;
  int    inject = -1;
  string mode   = "BATCH";

  localparam int MAX_BLOCK = 65536;
  int id_buf[MAX_BLOCK];
  int data_buf[MAX_BLOCK];
  int buf_cnt  = 0;
  int item_id  = 0;
  int cycle    = 0;
  int drv_i    = 0;
  logic [31:0] rng = 32'd20261206;

  function automatic logic [31:0] xorshift32(input logic [31:0] x);
    logic [31:0] y;
    y = x ^ (x << 13);
    y = y ^ (y >> 17);
    y = y ^ (y << 5);
    return y;
  endfunction

  task automatic flush_batch();
    if (buf_cnt > 0) begin
      dpi_score_block(buf_cnt, id_buf, data_buf);
      buf_cnt = 0;
    end
  endtask

  task automatic send_one(input int id, input int data);
    if (mode == "NONE") begin
      // 不跨 DPI 边界，只保留仿真循环本身，作为耗时地板对照
    end else if (mode == "PER") begin
      dpi_per_item(id, data);
    end else begin
      id_buf[buf_cnt]   = id;
      data_buf[buf_cnt] = data;
      buf_cnt++;
      if (buf_cnt == block) flush_batch();
    end
  endtask

  initial begin
    void'($value$plusargs("TXNS=%d",   txns));
    void'($value$plusargs("BLOCK=%d",  block));
    void'($value$plusargs("INJECT=%d", inject));
    if ($value$plusargs("MODE=%s", mode)) ;
    if (block > MAX_BLOCK) begin
      $fatal(1, "BLOCK=%0d exceeds MAX_BLOCK=%0d", block, MAX_BLOCK);
    end
    dpi_set_inject(inject);
    in_valid = 1'b0;
    in_data  = '0;
  end

  // negedge 驱动激励、采样 DUT 输出：posedge 沿 DUT 锁存，
  // 到 negedge 输出已稳定，不依赖调度顺序。
  always @(negedge clk) begin
    if (!done) begin
      cycle++;
      if (cycle <= 2) begin
        if (cycle == 2) rst_n <= 1'b1;
      end else if (cycle <= 2 + txns) begin
        drv_i = cycle - 3;
        rng = xorshift32(rng);
        if (drv_i == inject) in_data <= rng ^ 32'h0000_0001;
        else             in_data <= rng;
        in_valid <= 1'b1;
        if (out_valid) begin
          send_one(item_id, out_data);
          item_id++;
        end
      end else begin
        // 排空流水线最后一笔与批量缓冲尾包
        in_valid <= 1'b0;
        if (out_valid) begin
          send_one(item_id, out_data);
          item_id++;
        end
        if (mode != "PER") flush_batch();
        $display("SUMMARY txns=%0d mode=%s block=%0d calls=%0d items=%0d checksum=0x%h mismatches=%0d first_bad=%0d inject=%0d",
                 dpi_get_items(), mode, block, dpi_get_calls(), dpi_get_items(),
                 dpi_get_checksum(), dpi_get_mismatches(), dpi_get_first_bad(), inject);
        done = 1'b1;
      end
    end
  end
endmodule
