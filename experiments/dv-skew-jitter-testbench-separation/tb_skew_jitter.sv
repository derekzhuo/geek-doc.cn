`timescale 1ns/1ps

module tb;
  localparam integer N_CYCLES = 10;
  localparam integer NOMINAL_PERIOD_PS = 10000;
  localparam integer HALF_PERIOD_PS = 5000;

  reg clk_launch = 1'b0;
  reg clk_capture = 1'b0;
  reg d = 1'b0;
  reg rst_n = 1'b0;
  reg q1 = 1'b0;
  reg q2 = 1'b0;

  integer scenario = 0;
  integer skew_ps = 0;
  integer fault_mode = 0;
  integer checks = 0;
  integer errors = 0;
  integer launch_seen = 0;
  integer capture_seen = 0;

  function automatic integer time_ps;
    begin
      time_ps = $rtoi($realtime * 1000.0 + 0.5);
    end
  endfunction

  function automatic integer data_at(input integer n);
    begin
      case (n)
        0: data_at = 0;
        1: data_at = 1;
        2: data_at = 1;
        3: data_at = 0;
        4: data_at = 1;
        5: data_at = 0;
        6: data_at = 0;
        7: data_at = 1;
        8: data_at = 1;
        9: data_at = 0;
        default: data_at = 0;
      endcase
    end
  endfunction

  function automatic integer jitter_at(input integer n);
    begin
      case (scenario)
        3: begin
          case (n % 4)
            0: jitter_at = 0;
            1: jitter_at = 700;
            2: jitter_at = -500;
            default: jitter_at = 900;
          endcase
        end
        4: begin
          case (n)
            0: jitter_at = 0;
            1: jitter_at = 700;
            2: jitter_at = -500;
            3: jitter_at = 900;
            4: jitter_at = -1100;
            5: jitter_at = 300;
            6: jitter_at = -800;
            7: jitter_at = 1000;
            8: jitter_at = -200;
            default: jitter_at = 400;
          endcase
        end
        default: jitter_at = 0;
      endcase
    end
  endfunction

  function automatic integer expected_q2(input integer n);
    begin
      if (skew_ps + jitter_at(n) > 0)
        expected_q2 = data_at(n);
      else if (n == 0)
        expected_q2 = 0;
      else
        expected_q2 = data_at(n-1);
    end
  endfunction

  function automatic integer expected_q2_index(input integer n);
    begin
      if (skew_ps + jitter_at(n) > 0)
        expected_q2_index = n;
      else
        expected_q2_index = n-1;
    end
  endfunction

  function automatic [8*16-1:0] scenario_name(input integer s);
    begin
      case (s)
        0: scenario_name = "zero";
        1: scenario_name = "skew800";
        2: scenario_name = "skew1600";
        3: scenario_name = "jitter_repeat";
        4: scenario_name = "jitter_nonrepeat";
        default: scenario_name = "unknown";
      endcase
    end
  endfunction

  task automatic expect_int(
    input [8*40-1:0] what,
    input integer actual,
    input integer expected
  );
    begin
      checks = checks + 1;
      if (actual != expected) begin
        errors = errors + 1;
        $display("CHECK_FAIL what=%0s actual=%0d expected=%0d time_ps=%0d",
                 what, actual, expected, time_ps());
      end
    end
  endtask

  // The DUT is intentionally a zero-delay functional two-register path.
  always @(posedge clk_launch) begin
    if (!rst_n)
      q1 <= 1'b0;
    else
      q1 <= d;
  end

  always @(posedge clk_capture) begin
    if (!rst_n)
      q2 <= 1'b0;
    else
      q2 <= q1;
  end

  initial begin : configure
    integer unused;
    unused = $value$plusargs("SCENARIO=%d", scenario);
    unused = $value$plusargs("FAULT=%d", fault_mode);
    case (scenario)
      1: skew_ps = 800;
      2: skew_ps = 1600;
      default: skew_ps = 0;
    endcase
    if (fault_mode != 0 && scenario != 1) begin
      $display("CONFIG_ERROR fault reference requires SCENARIO=1");
      $fatal(2, "invalid fault configuration");
    end
    $display("CONFIG scenario=%0s skew_ps=%0d nominal_period_ps=%0d cycles=%0d fault_reference=%0d unit=ps",
             scenario_name(scenario), skew_ps, NOMINAL_PERIOD_PS,
             N_CYCLES, fault_mode);
    $display("WINDOW data_changes_at_launch_negedge earliest_capture_margin_ps=%0d latest_capture_margin_ps=%0d",
             HALF_PERIOD_PS - 1100,
             HALF_PERIOD_PS - 1600);
  end

  // Launch clock: rising edges at 5, 15, 25, ... ns.
  initial begin : generate_launch_clock
    integer n;
    #(HALF_PERIOD_PS / 1000.0);
    for (n = 0; n < N_CYCLES; n = n + 1) begin
      clk_launch = 1'b1;
      #(HALF_PERIOD_PS / 1000.0) clk_launch = 1'b0;
      if (n != N_CYCLES-1)
        #(HALF_PERIOD_PS / 1000.0);
    end
  end

  // Capture clock: edge_n = launch_edge_n + skew + deterministic_jitter[n].
  initial begin : generate_capture_clock
    integer n;
    integer delay_ps;
    delay_ps = HALF_PERIOD_PS + skew_ps + jitter_at(0);
    #(delay_ps / 1000.0);
    for (n = 0; n < N_CYCLES; n = n + 1) begin
      clk_capture = 1'b1;
      #(HALF_PERIOD_PS / 1000.0) clk_capture = 1'b0;
      if (n != N_CYCLES-1) begin
        delay_ps = HALF_PERIOD_PS + jitter_at(n+1) - jitter_at(n);
        #(delay_ps / 1000.0);
      end
    end
  end

  // Change input only at launch falling edges, away from every capture edge.
  initial begin : drive_data_history
    integer n;
    #0.002 rst_n = 1'b1;
    for (n = 0; n < N_CYCLES-1; n = n + 1) begin
      @(negedge clk_launch);
      d = data_at(n+1);
      $display("DATA cycle=%0d change_ps=%0d value=%0b", n+1, time_ps(), d);
    end
  end

  always @(posedge clk_launch) begin : monitor_launch
    integer n;
    integer now;
    integer period;
    n = launch_seen;
    now = time_ps();
    period = (n == 0) ? 0 : now - 5000 - (n-1)*NOMINAL_PERIOD_PS;
    if (n == 0)
      period = 0;
    else
      period = now - (5000 + (n-1)*NOMINAL_PERIOD_PS);
    $display("EDGE clock=launch cycle=%0d edge_ps=%0d period_ps=%0d nominal_period_ps=%0d",
             n, now, period, NOMINAL_PERIOD_PS);
    expect_int("launch_edge_ps", now, 5000 + n*NOMINAL_PERIOD_PS);
    if (n > 0)
      expect_int("launch_period_ps", period, NOMINAL_PERIOD_PS);
    #0.001;
    $display("SAMPLE reg=q1 cycle=%0d edge_ps=%0d d=%0b q1=%0b expected=%0d data_history_index=%0d",
             n, now, d, q1, data_at(n), n);
    expect_int("q1_sample", q1, data_at(n));
    launch_seen = launch_seen + 1;
  end

  always @(posedge clk_capture) begin : monitor_capture
    integer n;
    integer now;
    integer expected_edge;
    integer expected_period;
    integer actual_period;
    integer bad_edge;
    n = capture_seen;
    now = time_ps();
    expected_edge = 5000 + n*NOMINAL_PERIOD_PS + skew_ps + jitter_at(n);
    if (n == 0) begin
      actual_period = 0;
      expected_period = 0;
      bad_edge = expected_edge;
    end else begin
      actual_period = now - (5000 + (n-1)*NOMINAL_PERIOD_PS + skew_ps + jitter_at(n-1));
      expected_period = NOMINAL_PERIOD_PS + jitter_at(n) - jitter_at(n-1);
      // Deliberately wrong: a fixed spatial offset is accumulated every cycle.
      bad_edge = 5000 + (n-1)*NOMINAL_PERIOD_PS + skew_ps + jitter_at(n-1)
                 + NOMINAL_PERIOD_PS + skew_ps;
    end
    if (fault_mode != 0 && n > 0)
      expected_edge = bad_edge;
    $display("EDGE clock=capture cycle=%0d edge_ps=%0d period_ps=%0d skew_ps=%0d deterministic_jitter_ps=%0d reference_edge_ps=%0d",
             n, now, actual_period, skew_ps, jitter_at(n), expected_edge);
    expect_int((fault_mode != 0) ? "bad_accumulating_skew_reference" : "capture_edge_ps",
               now, expected_edge);
    if (fault_mode == 0 && n > 0)
      expect_int("capture_period_ps", actual_period, expected_period);
    #0.001;
    $display("SAMPLE reg=q2 cycle=%0d edge_ps=%0d q1=%0b q2=%0b expected=%0d data_history_index=%0d",
             n, now, q1, q2, expected_q2(n), expected_q2_index(n));
    expect_int("q2_sample", q2, expected_q2(n));
    capture_seen = capture_seen + 1;
  end

  initial begin : finish
    #(N_CYCLES * 10.0 + 8.0);
    expect_int("launch_edge_count", launch_seen, N_CYCLES);
    expect_int("capture_edge_count", capture_seen, N_CYCLES);
    $display("SELF_CHECK scenario=%0s checks=%0d errors=%0d launch_edges=%0d capture_edges=%0d final_time_ps=%0d",
             scenario_name(scenario), checks, errors, launch_seen,
             capture_seen, time_ps());
    if (errors == 0) begin
      $display("TEST_PASS scenario=%0s", scenario_name(scenario));
      $finish;
    end else begin
      $display("TEST_FAIL scenario=%0s errors=%0d", scenario_name(scenario), errors);
      $fatal(1, "self-check failed");
    end
  end
endmodule
