`timescale 1ns/1ps

module tb_shift_register;
  parameter integer N = 4;

  reg clk = 1'b0;
  reg rst_n = 1'b0;
  reg din = 1'b0;
  wire dout;

  reg [N-1:0] expected_q;
  integer cycle = 0;
  integer checks = 0;
  integer errors = 0;
  integer phase = 0;
  integer i;
  reg sampled_din;
  reg done = 1'b0;
  reg [N-1:0] before_q;

  shift_register #(.N(N)) dut (
    .clk(clk), .rst_n(rst_n), .din(din), .dout(dout)
  );

  always #5 clk = ~clk;

  task check_bit;
    input [255:0] label;
    input actual;
    input expected;
    begin
      checks = checks + 1;
      if (actual !== expected) begin
        errors = errors + 1;
        $display("CHECK phase=%0d cycle=%0d item=%0s actual=%b expected=%b verdict=FAIL",
                 phase, cycle, label, actual, expected);
      end
    end
  endtask

  // Drive only on the falling edge, so din is stable around the active edge.
  task drive_bit;
    input value;
    begin
      @(negedge clk);
      din = value;
      @(posedge clk);
      #2;
    end
  endtask

  task zeros;
    input integer count;
    integer k;
    begin
      for (k = 0; k < count; k = k + 1)
        drive_bit(1'b0);
    end
  endtask

  // Sampling after #1 observes values committed by nonblocking assignments.
  always @(posedge clk) begin
    if (rst_n && !done) begin
      sampled_din = din;
      before_q = expected_q;
      #1;
      cycle = cycle + 1;
      for (i = N-1; i > 0; i = i - 1)
        expected_q[i] = expected_q[i-1];
      expected_q[0] = sampled_din;

      $display("TRACE phase=%0d cycle=%0d din=%b before=%b q=%b dout=%b",
               phase, cycle, sampled_din, before_q, dut.q, dout);
      check_bit("dout", dout, expected_q[N-1]);
      for (i = 0; i < N; i = i + 1)
        check_bit("internal_stage", dut.q[i], expected_q[i]);
    end
  end

  initial begin
    $display("TEST_BEGIN N=%0d direction=q[0]_to_q[N-1] sample=posedge_plus_1ns", N);
    expected_q = {N{1'b0}};
    din = 1'b0;
    repeat (2) @(posedge clk);
    @(negedge clk);
    rst_n = 1'b1;

    // A single rising value localizes its complete path and exact N-cycle delay.
    phase = 1;
    $display("SEQUENCE name=single_hot purpose=locate_stage_and_delay");
    drive_bit(1'b1);
    zeros(2*N + 2);

    // Two separated values detect an illegal merge, overwrite, or extra tap.
    phase = 2;
    $display("SEQUENCE name=double_hot purpose=detect_merge_or_overwrite");
    drive_bit(1'b1);
    drive_bit(1'b0);
    drive_bit(1'b1);
    zeros(2*N + 2);

    // All-zero input verifies both a clean initial state and complete draining.
    phase = 3;
    $display("SEQUENCE name=all_zero purpose=injection_clear_and_discard");
    zeros(2*N + 3);

    if (expected_q !== {N{1'b0}}) begin
      errors = errors + 1;
      $display("CHECK item=final_zero actual=%b expected=0 verdict=FAIL", expected_q);
    end
    checks = checks + 1;
    done = 1'b1;
    $display("TEST_SUMMARY N=%0d cycles=%0d checks=%0d errors=%0d",
             N, cycle, checks, errors);
    if (errors == 0) begin
      $display("TEST_PASS N=%0d", N);
      $finish;
    end else begin
      $display("TEST_FAIL N=%0d", N);
      $fatal(1, "self-check failed with %0d errors", errors);
    end
  end
endmodule
