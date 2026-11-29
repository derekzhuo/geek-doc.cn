`timescale 1ns/1ps

module tb_tff_enable;
  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic en = 1'b0;
  logic q;

  string scenario;
  integer expected_gap_ns;
  integer expected_period_ns;
  integer expected_interval_ns;
  integer expected_events;
  integer expected_intervals;
  integer expected_high_samples;
  integer expected_complete_periods;
  integer checks = 0;
  integer errors = 0;
  integer q_events = 0;
  integer interval_count = 0;
  integer min_interval_ns = 0;
  integer max_interval_ns = 0;
  integer total_interval_ns = 0;
  integer high_samples = 0;
  integer sample_count = 0;
  integer complete_periods = 0;
  integer glitch_events = 0;
  integer hold_window_events = 0;
  integer unknown_events = 0;
  real last_event_time = 0.0;
  real last_rising_time = 0.0;
  real last_high_ns = 0.0;
  real last_posedge_time = 0.0;
  real interval_ns = 0.0;
  real period_ns = 0.0;
  logic have_event = 1'b0;
  logic have_rising = 1'b0;

  tff_enable dut (
      .clk(clk),
      .rst_n(rst_n),
      .en(en),
      .q(q)
  );

  always #5 clk = ~clk;

  task automatic expect_int(
      input string name,
      input integer actual,
      input integer expected
  );
    begin
      checks = checks + 1;
      if (actual !== expected) begin
        errors = errors + 1;
        $display("CHECK name=%s actual=%0d expected=%0d verdict=FAIL",
                 name, actual, expected);
      end else begin
        $display("CHECK name=%s actual=%0d expected=%0d verdict=PASS",
                 name, actual, expected);
      end
    end
  endtask

  always @(posedge clk) begin
    last_posedge_time = $realtime;
  end

  // All enable changes occur on falling edges, away from the active clock edge.
  always @(negedge clk) begin
    if (!rst_n) begin
      en <= 1'b0;
    end else if (scenario == "fixed") begin
      if (($realtime == 10.0) || ($realtime == 50.0) ||
          ($realtime == 90.0) || ($realtime == 130.0) ||
          ($realtime == 170.0) || ($realtime == 210.0) ||
          ($realtime == 250.0) || ($realtime == 290.0) ||
          ($realtime == 330.0))
        en <= 1'b1;
      else
        en <= 1'b0;
    end else if (scenario == "sparse") begin
      if (($realtime == 60.0) || ($realtime == 140.0) ||
          ($realtime == 220.0) || ($realtime == 300.0))
        en <= 1'b1;
      else if (($realtime == 80.0) || ($realtime == 160.0) ||
               ($realtime == 240.0) || ($realtime == 320.0))
        en <= 1'b0;
    end else begin
      en <= 1'b1;
    end
  end

  always @(q) begin
    if (rst_n && ($realtime < 355.0)) begin
      if ((q !== 1'b0) && (q !== 1'b1)) begin
        unknown_events = unknown_events + 1;
      end else begin
        q_events = q_events + 1;
        if ($realtime != last_posedge_time)
          glitch_events = glitch_events + 1;
        if (!en)
          hold_window_events = hold_window_events + 1;

        if (have_event) begin
          interval_ns = $realtime - last_event_time;
          interval_count = interval_count + 1;
          total_interval_ns = total_interval_ns + interval_ns;
          if ((interval_count == 1) || (interval_ns < min_interval_ns))
            min_interval_ns = interval_ns;
          if ((interval_count == 1) || (interval_ns > max_interval_ns))
            max_interval_ns = interval_ns;
          $display("Q_EVENT scenario=%s index=%0d time=%0t value=%b delta_ns=%.0f en=%b",
                   scenario, q_events, $time, q, interval_ns, en);
          if ((scenario == "sparse") && ((q_events % 2) == 1))
            expected_interval_ns = 70;
          else
            expected_interval_ns = expected_gap_ns;
          expect_int($sformatf("%s_event_%0d_interval_ns", scenario, q_events),
                     interval_ns, expected_interval_ns);
        end else begin
          $display("Q_EVENT scenario=%s index=%0d time=%0t value=%b en=%b",
                   scenario, q_events, $time, q, en);
        end

        if (q == 1'b0) begin
          if (have_rising)
            last_high_ns = $realtime - last_rising_time;
        end else begin
          if (have_rising) begin
            period_ns = $realtime - last_rising_time;
            complete_periods = complete_periods + 1;
            $display("FULL_PERIOD scenario=%s index=%0d high_ns=%.0f period_ns=%.0f duty_pct=%.3f",
                     scenario, complete_periods, last_high_ns, period_ns,
                     100.0 * last_high_ns / period_ns);
            expect_int($sformatf("%s_period_%0d_high_ns", scenario, complete_periods),
                       last_high_ns, expected_gap_ns);
            expect_int($sformatf("%s_period_%0d_ns", scenario, complete_periods),
                       period_ns, expected_period_ns);
          end
          last_rising_time = $realtime;
          have_rising = 1'b1;
        end
        last_event_time = $realtime;
        have_event = 1'b1;
      end
    end
  end

  // One sample per 10 ns represents one equal-duration bin in [15 ns, 355 ns).
  // Samples at 20, 30, ..., 340 ns represent the first 33 bins.
  // The final [345 ns, 355 ns) bin is sampled at 350 ns by the additional check below.
  always @(negedge clk) begin
    if (rst_n && ($realtime >= 20.0) && ($realtime <= 340.0)) begin
      sample_count = sample_count + 1;
      if (q === 1'b1)
        high_samples = high_samples + 1;
    end
  end

  initial begin
    $timeformat(-9, 0, "", 10);
    if (!$value$plusargs("SCENARIO=%s", scenario))
      scenario = "free";

    if (scenario == "free") begin
      expected_gap_ns = 10;
      expected_period_ns = 20;
    end else if (scenario == "fixed") begin
      expected_gap_ns = 40;
      expected_period_ns = 80;
    end else if (scenario == "sparse") begin
      expected_gap_ns = 10;
      expected_period_ns = 80;
    end else begin
      $fatal(2, "Unknown SCENARIO=%s", scenario);
    end

    $display("CONFIG scenario=%s active_edges=34 window_start_ns=15 window_stop_ns=355 sample_bin_ns=10 timescale=1ns/1ps",
             scenario);
    #10 rst_n = 1'b1;
  end

  // Add the final bin at 350 ns, then close the observation window at 355 ns.
  initial begin
    #350;
    sample_count = sample_count + 1;
    if (q === 1'b1)
      high_samples = high_samples + 1;

    #6;
    if (scenario == "sparse") begin
      expected_events = 8;
      expected_intervals = 7;
      expected_high_samples = 4;
      expected_complete_periods = 3;
    end else if (scenario == "fixed") begin
      expected_events = 9;
      expected_intervals = 8;
      expected_high_samples = 18;
      expected_complete_periods = 4;
    end else begin
      expected_events = 34;
      expected_intervals = 33;
      expected_high_samples = 17;
      expected_complete_periods = 16;
    end

    expect_int("q_events", q_events, expected_events);
    expect_int("event_intervals", interval_count, expected_intervals);
    expect_int("high_samples", high_samples, expected_high_samples);
    expect_int("sample_count", sample_count, 34);
    expect_int("complete_periods", complete_periods, expected_complete_periods);
    expect_int("glitch_events", glitch_events, 0);
    expect_int("hold_window_events", hold_window_events, 0);
    expect_int("unknown_events", unknown_events, 0);

    $display("METRIC scenario=%s window_start_ns=15 window_stop_ns=355 events=%0d event_intervals=%0d min_interval_ns=%0d max_interval_ns=%0d mean_interval_ns=%.3f high_samples=%0d samples=%0d level_duty_pct=%.3f complete_periods=%0d complete_period_high_ns=%.0f complete_period_ns=%.0f complete_period_duty_pct=%.3f glitch_events=%0d hold_window_events=%0d",
             scenario, q_events, interval_count, min_interval_ns,
             max_interval_ns, total_interval_ns * 1.0 / interval_count,
             high_samples, sample_count, 100.0 * high_samples / sample_count,
             complete_periods, last_high_ns, period_ns,
             100.0 * last_high_ns / period_ns, glitch_events,
             hold_window_events);

    if (errors == 0) begin
      $display("TEST_PASS scenario=%s checks=%0d errors=0 final_time=%0t",
               scenario, checks, $time);
      $finish;
    end else begin
      $display("TEST_FAIL scenario=%s checks=%0d errors=%0d final_time=%0t",
               scenario, checks, errors, $time);
      $fatal(1, "Self-check failed");
    end
  end
endmodule
