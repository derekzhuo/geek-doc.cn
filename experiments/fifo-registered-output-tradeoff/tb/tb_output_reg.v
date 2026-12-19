`timescale 1ns/1ps

module tb_output_reg;
  reg wclk = 0;
  reg rclk = 0;
  reg wrst_n = 0;
  reg rrst_n = 0;
  reg winc = 0;
  reg rinc = 0;
  reg [7:0] wdata = 0;

  wire wfull0, wfull1;
  wire [7:0] rdata0, rdata1;
  wire rvalid0, rvalid1;
  wire rempty0, rempty1;

  fifo_output_reg_variants #(.OUT_REG(0)) u_direct (
    .wclk(wclk), .wrst_n(wrst_n), .winc(winc), .wdata(wdata), .wfull(wfull0),
    .rclk(rclk), .rrst_n(rrst_n), .rinc(rinc), .rdata(rdata0),
    .rvalid(rvalid0), .rempty(rempty0)
  );

  fifo_output_reg_variants #(.OUT_REG(1)) u_registered (
    .wclk(wclk), .wrst_n(wrst_n), .winc(winc), .wdata(wdata), .wfull(wfull1),
    .rclk(rclk), .rrst_n(rrst_n), .rinc(rinc), .rdata(rdata1),
    .rvalid(rvalid1), .rempty(rempty1)
  );

  always #5 wclk = ~wclk;   // 100 MHz 名义波形，仅用于功能仿真
  always #7 rclk = ~rclk;   // 约 71.4 MHz；不用于推导器件 fmax

  integer r_cycle = 0;
  integer req0 = 0, req1 = 0;
  integer got0 = 0, got1 = 0;
  integer errors = 0;
  integer i;
  integer req_c0 [0:7];
  integer req_c1 [0:7];
  integer first_req0 = -1, first_req1 = -1;
  integer first_resp0 = -1, first_resp1 = -1;
  integer last_resp0 = -1, last_resp1 = -1;
  integer lat0_min = 999, lat0_max = 0;
  integer lat1_min = 999, lat1_max = 0;
  integer lat;
  reg [7:0] expected [0:7];

  initial begin
    for (i = 0; i < 8; i = i + 1)
      expected[i] = 8'h41 + i;

    $display("============================================================");
    $display("异步 FIFO 标准请求读口：DIRECT(OUT_REG=0) vs REGISTERED(OUT_REG=1)");
    $display("DEPTH=16 WIDTH=8; wclk period=10ns; rclk period=14ns");
    $display("请求沿记录 raddr；响应在 rvalid 拉高的读时钟沿被采样");
    $display("------------------------------------------------------------");

    @(negedge wclk);
    wrst_n = 1;
    @(negedge rclk);
    rrst_n = 1;
    repeat (2) @(negedge wclk);

    for (i = 0; i < 8; i = i + 1) begin
      @(negedge wclk);
      winc  = 1;
      wdata = expected[i];
    end
    @(negedge wclk);
    winc = 0;
    $display("WRITE: A..H 已在 wclk 连续写入 8 项");

    while (rempty0 === 1'b1)
      @(negedge rclk);
    repeat (2) @(negedge rclk);

    @(negedge rclk);
    rinc = 1;
    repeat (8) @(negedge rclk);
    @(negedge rclk);
    rinc = 0;

    wait (got0 == 8 && got1 == 8);
    #1;

    $display("------------------------------------------------------------");
    $display("RESULT DIRECT: requests=%0d responses=%0d order_errors=%0d",
             req0, got0, errors);
    $display("RESULT DIRECT: latency_rclk=%0d..%0d first_req_cycle=%0d first_resp_cycle=%0d response_span=%0d",
             lat0_min, lat0_max, first_req0, first_resp0, last_resp0-first_resp0);
    $display("RESULT REGISTERED: requests=%0d responses=%0d order_errors=%0d",
             req1, got1, errors);
    $display("RESULT REGISTERED: latency_rclk=%0d..%0d first_req_cycle=%0d first_resp_cycle=%0d response_span=%0d",
             lat1_min, lat1_max, first_req1, first_resp1, last_resp1-first_resp1);

    if (req0 != 8 || req1 != 8) begin
      $display("CHECK FAIL: 两个变体都应接受 8 次请求");
      errors = errors + 1;
    end
    if (got0 != 8 || got1 != 8) begin
      $display("CHECK FAIL: 两个变体都应收到 8 个响应");
      errors = errors + 1;
    end
    if (lat0_min != 1 || lat0_max != 1) begin
      $display("CHECK FAIL: DIRECT 每个请求的响应延迟应为 1 个 rclk");
      errors = errors + 1;
    end
    if (lat1_min != 2 || lat1_max != 2) begin
      $display("CHECK FAIL: REGISTERED 每个请求的响应延迟应为 2 个 rclk");
      errors = errors + 1;
    end
    if (last_resp0-first_resp0 != 7 || last_resp1-first_resp1 != 7) begin
      $display("CHECK FAIL: 连续 8 个响应应每拍一个，首末响应间隔 7 拍");
      errors = errors + 1;
    end

    $display("SUMMARY: CHECK 失败 = %0d", errors);
    if (errors != 0)
      $display("TEST FAIL");
    else
      $display("TEST PASS");
    $finish;
  end

  // 在沿上、NBA 更新前采样：请求沿看到 rinc/rempty，响应沿看到上一拍更新的 valid。
  always @(posedge rclk) begin
    r_cycle = r_cycle + 1;

    if (rrst_n && rinc && !rempty0) begin
      if (req0 < 8) req_c0[req0] = r_cycle;
      if (first_req0 < 0) first_req0 = r_cycle;
      req0 = req0 + 1;
      $display("REQ  DIRECT     c=%0d index=%0d", r_cycle, req0);
    end
    if (rrst_n && rinc && !rempty1) begin
      if (req1 < 8) req_c1[req1] = r_cycle;
      if (first_req1 < 0) first_req1 = r_cycle;
      req1 = req1 + 1;
    end

    if (rrst_n && rvalid0) begin
      if (got0 >= 8) begin
        $display("CHECK FAIL: DIRECT 出现多余响应");
        errors = errors + 1;
      end else begin
        lat = r_cycle - req_c0[got0];
        if (lat < lat0_min) lat0_min = lat;
        if (lat > lat0_max) lat0_max = lat;
        if (rdata0 !== expected[got0]) begin
          $display("CHECK FAIL: DIRECT 第 %0d 个响应 data=%02x expected=%02x",
                   got0, rdata0, expected[got0]);
          errors = errors + 1;
        end
        if (first_resp0 < 0) first_resp0 = r_cycle;
        last_resp0 = r_cycle;
        $display("RESP DIRECT     c=%0d index=%0d data=%s latency=%0d",
                 r_cycle, got0, rdata0, lat);
      end
      got0 = got0 + 1;
    end

    if (rrst_n && rvalid1) begin
      if (got1 >= 8) begin
        $display("CHECK FAIL: REGISTERED 出现多余响应");
        errors = errors + 1;
      end else begin
        lat = r_cycle - req_c1[got1];
        if (lat < lat1_min) lat1_min = lat;
        if (lat > lat1_max) lat1_max = lat;
        if (rdata1 !== expected[got1]) begin
          $display("CHECK FAIL: REGISTERED 第 %0d 个响应 data=%02x expected=%02x",
                   got1, rdata1, expected[got1]);
          errors = errors + 1;
        end
        if (first_resp1 < 0) first_resp1 = r_cycle;
        last_resp1 = r_cycle;
        $display("RESP REGISTERED c=%0d index=%0d data=%s latency=%0d",
                 r_cycle, got1, rdata1, lat);
      end
      got1 = got1 + 1;
    end
  end

  initial begin
    #10000;
    $display("TEST FAIL: timeout waiting for responses");
    $finish;
  end

endmodule
