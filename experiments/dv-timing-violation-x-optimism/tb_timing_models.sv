`timescale 1ns/1ps

module tb_timing_models;
  reg clk = 1'b0;
  reg d = 1'b0;
  wire q_hold;
  wire q_force_x;
  wire q_random;
  wire grant_hold;
  wire grant_force_x;
  wire grant_random;

  timing_capture #(.MODEL(0)) u_hold (
    .clk(clk), .d(d), .q(q_hold)
  );
  timing_capture #(.MODEL(1)) u_force_x (
    .clk(clk), .d(d), .q(q_force_x)
  );
  timing_capture #(.MODEL(2)) u_random (
    .clk(clk), .d(d), .q(q_random)
  );
  optimistic_consumer u_hold_consumer (
    .captured(q_hold), .grant(grant_hold)
  );
  optimistic_consumer u_force_x_consumer (
    .captured(q_force_x), .grant(grant_force_x)
  );
  optimistic_consumer u_random_consumer (
    .captured(q_random), .grant(grant_random)
  );

  task pulse_clock;
    begin
      #5 clk = 1'b1;
      #1;
      #4 clk = 1'b0;
    end
  endtask

  task check_bit;
    input [8*40-1:0] label;
    input actual;
    input expected;
    begin
      if (actual !== expected) begin
        $display("CHECK_FAIL label=%0s actual=%b expected=%b time=%0t", label, actual, expected, $time);
        $fatal(1, "independent expectation mismatch");
      end
    end
  endtask

  initial begin
    $dumpfile("results/timing_models.vcd");
    $dumpvars(0, tb_timing_models);

    d = 1'b0;
    pulse_clock();
    $display("NORMAL time=%0t hold=%b/%b force_x=%b/%b random=%b/%b", $time, q_hold, grant_hold, q_force_x, grant_force_x, q_random, grant_random);
    check_bit("normal hold q", q_hold, 1'b0);
    check_bit("normal force-x q", q_force_x, 1'b0);
    check_bit("normal random q", q_random, 1'b0);
    check_bit("normal hold grant", grant_hold, 1'b0);
    check_bit("normal force-x grant", grant_force_x, 1'b0);
    check_bit("normal random grant", grant_random, 1'b0);

    #4 d = 1'b1;
    #1 clk = 1'b1;
    #1;
    $display("VIOLATION time=%0t hold=%b/%b force_x=%b/%b random=%b/%b", $time, q_hold, grant_hold, q_force_x, grant_force_x, q_random, grant_random);
    check_bit("violation hold q", q_hold, 1'b0);
    check_bit("violation force-x q", q_force_x, 1'bx);
    check_bit("violation hold grant", grant_hold, 1'b0);
    check_bit("violation force-x optimistic grant", grant_force_x, 1'b0);
    if ((q_random !== 1'b0) && (q_random !== 1'b1)) begin
      $fatal(1, "random abstraction did not resolve to a two-state bit");
    end
    if (grant_random !== q_random) begin
      $fatal(1, "random abstraction consumer did not follow resolved bit");
    end
    if ((q_random == 1'b0) && (grant_force_x !== grant_random)) begin
      $fatal(1, "zero-resolution path differs from X-optimistic else path");
    end
    if ((q_random == 1'b1) && (grant_force_x === grant_random)) begin
      $fatal(1, "one-resolution path must differ from X-optimistic else path");
    end

    $display("RANDOM_RESOLUTION value=%b note=model_choice_not_hardware_probability", q_random);
    $display("X_OPTIMISM source_q=%b consumer_grant=%b", q_force_x, grant_force_x);
    $display("PASS normal_and_violation_vectors");
    $finish;
  end
endmodule
