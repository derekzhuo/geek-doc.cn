`timescale 1ns/1ps

module tb_riscv_regfile;
  reg             clk = 1'b0;
  reg             rst_n = 1'b0;
  reg             we = 1'b0;
  reg [4:0]       waddr = 5'd0;
  reg [63:0]      wdata = 64'd0;
  reg [4:0]       raddr1 = 5'd0;
  reg [4:0]       raddr2 = 5'd0;
  wire [63:0]     rdata1;
  wire [63:0]     rdata2;

  riscv_regfile_32x64 #(.XLEN(64)) dut (
    .clk(clk), .rst_n(rst_n), .we(we), .waddr(waddr), .wdata(wdata),
    .raddr1(raddr1), .raddr2(raddr2), .rdata1(rdata1), .rdata2(rdata2)
  );

  reg [63:0] exp [0:31];
  reg [63:0] rng = 64'h0123_4567_89ab_cdef;
  reg [63:0] draw;
  integer i, cyc;
  integer err_x0 = 0, err_walk = 0, err_rand = 0, err_reset = 0, checks = 0;

  function [63:0] rnd();
    reg [63:0] x;
    begin
      x = rng;
      x = x ^ (x << 13);
      x = x ^ (x >> 7);
      x = x ^ (x << 17);
      rng = x;
      rnd = x;
    end
  endfunction

  // 组合读输出是本拍写生效前的旧值（read-first），在时钟沿之前核对
  task step_clock(input integer kind);
    begin
      #1;
      checks = checks + 2;
      if (rdata1 !== ((raddr1 == 5'd0) ? 64'd0 : exp[raddr1])) begin
        if (kind == 0) err_x0 = err_x0 + 1;
        else if (kind == 1) err_walk = err_walk + 1;
        else err_rand = err_rand + 1;
        $display("MISMATCH rdata1 kind=%0d raddr1=%0d got=%h exp=%h", kind, raddr1, rdata1, (raddr1 == 5'd0) ? 64'd0 : exp[raddr1]);
      end
      if (rdata2 !== ((raddr2 == 5'd0) ? 64'd0 : exp[raddr2])) begin
        if (kind == 0) err_x0 = err_x0 + 1;
        else if (kind == 1) err_walk = err_walk + 1;
        else err_rand = err_rand + 1;
        $display("MISMATCH rdata2 kind=%0d raddr2=%0d got=%h exp=%h", kind, raddr2, rdata2, (raddr2 == 5'd0) ? 64'd0 : exp[raddr2]);
      end
      #4 clk = 1'b1;
      #5 clk = 1'b0;
      if (rst_n && we && (waddr != 5'd0))
        exp[waddr] <= wdata;
    end
  endtask

  initial begin
    for (i = 0; i < 32; i = i + 1) exp[i] = 64'd0;

    // 1) 复位期间：x0 恒零，阵列不复位（x1~x31 初值未定义，不作断言）
    rst_n = 1'b0; we = 1'b0; raddr1 = 5'd0; raddr2 = 5'd0;
    step_clock(0);

    // 2) x0 写忽略：连续 100 组随机数据写 x0，两个读端口都读到 0
    rst_n = 1'b1; we = 1'b1; waddr = 5'd0;
    for (i = 0; i < 100; i = i + 1) begin
      wdata = rnd();
      raddr1 = 5'd0; raddr2 = 5'd0;
      step_clock(0);
    end
    $display("PHASE x0_ignore: checks=%0d err_x0=%0d", checks, err_x0);

    // 3) 全寄存器遍历：x1~x31 逐个写入伪随机值，双读端口核对；再反序读回
    we = 1'b1;
    for (i = 1; i < 32; i = i + 1) begin
      waddr = i[4:0];
      wdata = rnd();
      raddr1 = (i > 1) ? (i[4:0] - 5'd1) : 5'd0;
      raddr2 = (i > 2) ? (i[4:0] - 5'd2) : 5'd0;
      step_clock(1);
    end
    we = 1'b0;
    for (i = 31; i >= 1; i = i - 1) begin
      raddr1 = i[4:0];
      raddr2 = (i == 1) ? 5'd0 : (i[4:0] - 5'd1);
      step_clock(1);
    end
    $display("PHASE walk_32: checks=%0d err_walk=%0d", checks, err_walk);

    // 4) 复位期间写关闭：rst_n=0 写 x7，x7 原值不得变化
    we = 1'b1; waddr = 7; wdata = 64'hdead_beef_cafe_babe;
    raddr1 = 7; raddr2 = 0; rst_n = 1'b0;
    step_clock(1);
    if (rdata1 !== exp[7]) err_reset = err_reset + 1;
    $display("PHASE reset_gate: err_reset=%0d", err_reset);

    // 5) 随机 2R1W 压力：2000 拍，双读端口逐拍对照参考模型
    rst_n = 1'b1;
    for (cyc = 0; cyc < 2000; cyc = cyc + 1) begin
      draw = rnd(); we = draw[0]; waddr = draw[4:0];
      wdata = rnd();
      draw = rnd(); raddr1 = draw[4:0];
      draw = rnd(); raddr2 = draw[4:0];
      step_clock(2);
    end
    $display("PHASE random_2r1w: cycles=2000 checks=%0d err_rand=%0d", checks, err_rand);
    $display("RESULT=%s (err_x0=%0d err_walk=%0d err_reset=%0d err_rand=%0d)",
             ((err_x0 + err_walk + err_reset + err_rand) == 0) ? "PASS" : "FAIL",
             err_x0, err_walk, err_reset, err_rand);
    $finish;
  end
endmodule
