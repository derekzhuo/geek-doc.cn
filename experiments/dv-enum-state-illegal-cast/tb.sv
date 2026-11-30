`timescale 1ns/1ps
module tb;
  import fsm_types::*;
  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic advance = 1'b1;
  logic inject_valid = 1'b0;
  logic [2:0] inject_value = 3'd0;
  logic busy, done;
  logic [2:0] state_o;
  integer checks = 0;
  integer failures = 0;
  integer row_failures;
  integer fd;
  integer i;
  logic [2:0] observed;

  enum_fsm dut (.*);
  always #5 clk = ~clk;

  task automatic check(input string name, input logic [2:0] actual,
                       input logic [2:0] expected);
    begin
      checks = checks + 1;
      if (actual !== expected) begin
        failures = failures + 1;
        row_failures = row_failures + 1;
        $display("MISMATCH check=%s actual=%b expected=%b", name, actual, expected);
      end
    end
  endtask

  task automatic reset_dut;
    begin
      @(negedge clk); rst_n = 1'b0;
      @(negedge clk); rst_n = 1'b1;
    end
  endtask

  task automatic emit_row(input string scenario, input logic [2:0] injected);
    begin
      observed = dut.state;
      $display("OBS scenario=%s injected=%b final=%b busy=%b done=%b checks=%0d status=%s",
               scenario, injected, observed, busy, done, checks,
               row_failures == 0 ? "PASS" : "FAIL");
      $fdisplay(fd, "%s,%b,%b,%b,%b,%0d,%s", scenario, injected, observed,
                busy, done, checks, row_failures == 0 ? "PASS" : "FAIL");
    end
  endtask

  task automatic run_cast(input string scenario, input logic [2:0] raw,
                          input logic [2:0] expected_next);
    begin
      reset_dut();
      row_failures = 0;
      @(negedge clk);
      dut.state = state_t'(raw);
      #1;
      check("cast_value", dut.state, raw);
      check("cast_busy_safe", busy, (raw == 3'd1 || raw == 3'd3));
      check("cast_done_safe", done, raw == 3'd2);
      @(posedge clk); #1;
      check("next_state", dut.state, expected_next);
      check("busy_safe", busy, (expected_next == 3'd1 || expected_next == 3'd3));
      check("done_safe", done, expected_next == 3'd2);
      emit_row(scenario, raw);
    end
  endtask

  task automatic run_force;
    begin
      reset_dut();
      row_failures = 0;
      @(negedge clk);
      force dut.state = state_t'(3'd6);
      #1;
      check("force_value", dut.state, 3'd6);
      check("force_busy_safe", busy, 1'b0);
      check("force_done_safe", done, 1'b0);
      release dut.state;
      @(posedge clk); #1;
      check("release_recovered", dut.state, 3'd0);
      check("release_busy_safe", busy, 1'b0);
      check("release_done_safe", done, 1'b0);
      emit_row("FORCE6", 3'd6);
    end
  endtask

  task automatic run_x;
    begin
      reset_dut();
      row_failures = 0;
      @(negedge clk);
      force dut.state = state_t'(3'bxxx);
      #1;
      check("x_seen", $isunknown(dut.state), 1'b1);
      check("x_busy_safe", busy, 1'b0);
      check("x_done_safe", done, 1'b0);
      release dut.state;
      @(posedge clk); #1;
      check("x_recovered", dut.state, 3'd0);
      check("x_busy_safe", busy, 1'b0);
      check("x_done_safe", done, 1'b0);
      emit_row("X", 3'bxxx);
    end
  endtask

  initial begin
    fd = $fopen("results.csv", "w");
    $fdisplay(fd, "scenario,injected,final,busy,done,cumulative_checks,status");
    run_cast("LEGAL_IDLE", 3'd0, 3'd1);
    run_cast("LEGAL_LOAD", 3'd1, 3'd3);
    run_cast("LEGAL_RUN",  3'd3, 3'd2);
    run_cast("LEGAL_DONE", 3'd2, 3'd0);
    for (i = 4; i < 8; i = i + 1)
      run_cast($sformatf("CAST%0d", i), i[2:0], 3'd0);
    run_force();
    run_x();
    $fclose(fd);
    $display("SUMMARY scenarios=10 checks=%0d failures=%0d", checks, failures);
    if (failures != 0)
      $fatal(1, "SELF_CHECK_FAILED failures=%0d", failures);
    $display("SELF_CHECK_PASS");
    $finish;
  end
endmodule
