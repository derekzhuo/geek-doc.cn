`timescale 1ns/1ps

module tb_fsm_recovery;
  logic clk = 1'b0;
  logic rst = 1'b0;
  logic start = 1'b0;
  logic finish = 1'b0;
  logic ack = 1'b0;

  logic bin_busy, bin_done;
  logic one_busy, one_done;
  logic gray_busy, gray_done;

  integer tests = 0;
  integer passed = 0;
  integer failed = 0;

  fsm #(
    .WIDTH(2), .IDLE(2'b00), .RUN(2'b01), .DONE(2'b10)
  ) dut_bin (
    .clk(clk), .rst(rst), .start(start), .finish(finish), .ack(ack),
    .busy(bin_busy), .done(bin_done)
  );

  fsm #(
    .WIDTH(3), .IDLE(3'b001), .RUN(3'b010), .DONE(3'b100)
  ) dut_one (
    .clk(clk), .rst(rst), .start(start), .finish(finish), .ack(ack),
    .busy(one_busy), .done(one_done)
  );

  fsm #(
    .WIDTH(2), .IDLE(2'b00), .RUN(2'b01), .DONE(2'b11)
  ) dut_gray (
    .clk(clk), .rst(rst), .start(start), .finish(finish), .ack(ack),
    .busy(gray_busy), .done(gray_done)
  );

  always #5 clk = ~clk;

  task automatic drive(input logic s, input logic f, input logic a);
    begin
      @(negedge clk);
      #1;
      start = s;
      finish = f;
      ack = a;
      @(posedge clk);
      #1;
    end
  endtask

  task automatic reset_assert_and_sample;
    begin
      @(negedge clk);
      #1;
      rst = 1'b1;
      start = 1'b0;
      finish = 1'b0;
      ack = 1'b0;
      @(posedge clk);
      #1;
    end
  endtask

  task automatic reset_release;
    begin
      @(negedge clk);
      #1;
      rst = 1'b0;
    end
  endtask

  task automatic record(
    input string encoding,
    input string kind,
    input logic [2:0] expected_state,
    input logic [2:0] actual_state,
    input logic [1:0] expected_bd,
    input logic [1:0] actual_bd
  );
    begin
      tests = tests + 1;
      if ((actual_state === expected_state) && (actual_bd === expected_bd)) begin
        passed = passed + 1;
      end else begin
        failed = failed + 1;
        $display("DIAG encoding=%s kind=%s expected_state=%03b actual_state=%03b expected_bd=%02b actual_bd=%02b",
                 encoding, kind, expected_state, actual_state, expected_bd, actual_bd);
      end
    end
  endtask

  task automatic check_bin(
    input string kind, input logic [1:0] expected_state,
    input logic [1:0] expected_bd
  );
    record("binary", kind, {1'b0, expected_state}, {1'b0, dut_bin.state},
           expected_bd, {bin_busy, bin_done});
  endtask

  task automatic check_one(
    input string kind, input logic [2:0] expected_state,
    input logic [1:0] expected_bd
  );
    record("onehot", kind, expected_state, dut_one.state,
           expected_bd, {one_busy, one_done});
  endtask

  task automatic check_gray(
    input string kind, input logic [1:0] expected_state,
    input logic [1:0] expected_bd
  );
    record("gray", kind, {1'b0, expected_state}, {1'b0, dut_gray.state},
           expected_bd, {gray_busy, gray_done});
  endtask

  task automatic legal_path_bin;
    begin
      drive(0, 0, 0); check_bin("idle_hold", 2'b00, 2'b00);
      drive(1, 0, 0); check_bin("to_run", 2'b01, 2'b10);
      drive(0, 0, 0); check_bin("run_hold", 2'b01, 2'b10);
      drive(0, 1, 0); check_bin("to_done", 2'b10, 2'b01);
      drive(0, 0, 0); check_bin("done_hold", 2'b10, 2'b01);
      drive(0, 0, 1); check_bin("to_idle", 2'b00, 2'b00);
    end
  endtask

  task automatic legal_path_one;
    begin
      drive(0, 0, 0); check_one("idle_hold", 3'b001, 2'b00);
      drive(1, 0, 0); check_one("to_run", 3'b010, 2'b10);
      drive(0, 0, 0); check_one("run_hold", 3'b010, 2'b10);
      drive(0, 1, 0); check_one("to_done", 3'b100, 2'b01);
      drive(0, 0, 0); check_one("done_hold", 3'b100, 2'b01);
      drive(0, 0, 1); check_one("to_idle", 3'b001, 2'b00);
    end
  endtask

  task automatic legal_path_gray;
    begin
      drive(0, 0, 0); check_gray("idle_hold", 2'b00, 2'b00);
      drive(1, 0, 0); check_gray("to_run", 2'b01, 2'b10);
      drive(0, 0, 0); check_gray("run_hold", 2'b01, 2'b10);
      drive(0, 1, 0); check_gray("to_done", 2'b11, 2'b01);
      drive(0, 0, 0); check_gray("done_hold", 2'b11, 2'b01);
      drive(0, 0, 1); check_gray("to_idle", 2'b00, 2'b00);
    end
  endtask

  task inject_bin(input logic [1:0] value);
    begin
      @(negedge clk);
      #1;
      force dut_bin.state = value;
      $display("INJECT encoding=binary pattern=%03b force_time=%0t", {1'b0, value}, $time);
      #1;
      release dut_bin.state;
      $display("RELEASE encoding=binary release_time=%0t", $time);
      @(posedge clk);
      #1;
      check_bin("illegal", 2'b00, 2'b00);
    end
  endtask

  task inject_one(input logic [2:0] value);
    begin
      @(negedge clk);
      #1;
      force dut_one.state = value;
      $display("INJECT encoding=onehot pattern=%03b force_time=%0t", value, $time);
      #1;
      release dut_one.state;
      $display("RELEASE encoding=onehot release_time=%0t", $time);
      @(posedge clk);
      #1;
      check_one("illegal", 3'b001, 2'b00);
    end
  endtask

  task inject_gray(input logic [1:0] value);
    begin
      @(negedge clk);
      #1;
      force dut_gray.state = value;
      $display("INJECT encoding=gray pattern=%03b force_time=%0t", {1'b0, value}, $time);
      #1;
      release dut_gray.state;
      $display("RELEASE encoding=gray release_time=%0t", $time);
      @(posedge clk);
      #1;
      check_gray("illegal", 2'b00, 2'b00);
    end
  endtask

  task automatic reset_paths_bin;
    begin
      drive(1, 0, 0);
      reset_assert_and_sample();
      check_bin("reset_from_run", 2'b00, 2'b00);
      reset_release();
      drive(1, 0, 0);
      drive(0, 1, 0);
      reset_assert_and_sample();
      check_bin("reset_from_done", 2'b00, 2'b00);
      reset_release();
    end
  endtask

  task automatic reset_paths_one;
    begin
      drive(1, 0, 0);
      reset_assert_and_sample();
      check_one("reset_from_run", 3'b001, 2'b00);
      reset_release();
      drive(1, 0, 0);
      drive(0, 1, 0);
      reset_assert_and_sample();
      check_one("reset_from_done", 3'b001, 2'b00);
      reset_release();
    end
  endtask

  task automatic reset_paths_gray;
    begin
      drive(1, 0, 0);
      reset_assert_and_sample();
      check_gray("reset_from_run", 2'b00, 2'b00);
      reset_release();
      drive(1, 0, 0);
      drive(0, 1, 0);
      reset_assert_and_sample();
      check_gray("reset_from_done", 2'b00, 2'b00);
      reset_release();
    end
  endtask

  initial begin
    $timeformat(-9, 3, " ns", 10);
`ifndef FAULTY_DEFAULT
    $dumpfile("results/fsm_recovery.vcd");
    $dumpvars(0, tb_fsm_recovery);
`endif

    reset_assert_and_sample();
    check_bin("reset_initial", 2'b00, 2'b00);
    reset_release();
    legal_path_bin();
    reset_paths_bin();
    inject_bin(2'b11);

    reset_assert_and_sample();
    check_one("reset_initial", 3'b001, 2'b00);
    reset_release();
    legal_path_one();
    reset_paths_one();
    inject_one(3'b000);
    inject_one(3'b011);
    inject_one(3'b101);
    inject_one(3'b110);
    inject_one(3'b111);

    reset_assert_and_sample();
    check_gray("reset_initial", 2'b00, 2'b00);
    reset_release();
    legal_path_gray();
    reset_paths_gray();
    inject_gray(2'b10);

    $display("SUMMARY tests=%0d passed=%0d failed=%0d", tests, passed, failed);
    if (failed == 0) begin
      $display("RESULT PASS");
      $finish;
    end else begin
      $display("RESULT FAIL");
      $fatal(1, "recovery specification violated");
    end
  end
endmodule
