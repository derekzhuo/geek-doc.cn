`timescale 1ns/1ps

module tb_master_slave;
    reg clk;
    reg d;
    wire m;
    wire q;

    integer checks;
    integer errors;
    integer m_events;
    integer q_events;
    time last_m_event_time;
    time last_q_event_time;
    reg last_m_event_value;
    reg last_q_event_value;
    string vcd_path;

    master_slave_ff dut (
        .clk(clk),
        .d(d),
        .m(m),
        .q(q)
    );

    initial begin
        $timeformat(-9, 0, "", 1);
        checks = 0;
        errors = 0;
        m_events = 0;
        q_events = 0;
        last_m_event_time = 0;
        last_q_event_time = 0;
        last_m_event_value = 1'bx;
        last_q_event_value = 1'bx;
    end

    initial begin
        if (!$value$plusargs("VCD=%s", vcd_path))
            vcd_path = "build/wave.vcd";
        $dumpfile(vcd_path);
        $dumpvars(0, tb_master_slave);
    end

    always @(m) begin
        m_events = m_events + 1;
        last_m_event_time = $time;
        last_m_event_value = m;
        $display("M_EVENT id=%0d time=%0t m=%0b", m_events, $time, m);
    end

    always @(q) begin
        q_events = q_events + 1;
        last_q_event_time = $time;
        last_q_event_value = q;
        $display("Q_EVENT id=%0d time=%0t q=%0b", q_events, $time, q);
    end

    task check_point;
        input string name;
        input reg expected_m;
        input reg expected_q;
        input time expected_m_time;
        input time expected_q_time;
        input integer expected_m_events;
        input integer expected_q_events;
        reg failed;
        begin
            checks = checks + 1;
            failed = (m !== expected_m) ||
                     (q !== expected_q) ||
                     (last_m_event_time !== expected_m_time) ||
                     (last_q_event_time !== expected_q_time) ||
                     (last_m_event_value !== expected_m) ||
                     (last_q_event_value !== expected_q) ||
                     (m_events !== expected_m_events) ||
                     (q_events !== expected_q_events);
            if (failed)
                errors = errors + 1;
            $display("CHECK id=%0d name=%s check_time=%0t expected_m=%0b actual_m=%0b expected_q=%0b actual_q=%0b expected_m_time=%0t last_m_event_time=%0t expected_q_time=%0t last_q_event_time=%0t expected_m_events=%0d actual_m_events=%0d expected_q_events=%0d actual_q_events=%0d verdict=%s",
                     checks, name, $time,
                     expected_m, m, expected_q, q,
                     expected_m_time, last_m_event_time,
                     expected_q_time, last_q_event_time,
                     expected_m_events, m_events,
                     expected_q_events, q_events,
                     failed ? "FAIL" : "PASS");
        end
    endtask

    initial begin
        clk = 1'b0;
        d = 1'b0;

        #2 d = 1'b1;
        #1 check_point("low_master_follows", 1'b1, 1'bx, 2, 0, 2, 0);
        #1 clk = 1'b1;
        #1 check_point("first_rising_capture", 1'b1, 1'b1, 2, 4, 2, 1);
        #1 clk = 1'b0;
        #1 check_point("falling_edge_holds_q", 1'b1, 1'b1, 2, 4, 2, 1);
        #1 d = 1'b0;
        #1 check_point("next_value_only_in_m", 1'b0, 1'b1, 8, 4, 3, 1);
        #1 clk = 1'b1;
        #1 check_point("target_rising_capture", 1'b0, 1'b0, 8, 10, 3, 2);
        #1 d = 1'b1;
        #1 check_point("high_input_isolated", 1'b0, 1'b0, 8, 10, 3, 2);
        #1 clk = 1'b0;
        #2 d = 1'b0;
        #2 d = 1'b1;
        #1 check_point("low_changes_do_not_touch_q", 1'b1, 1'b0, 18, 10, 6, 2);
        #1 clk = 1'b1;
        #1 check_point("second_rising_capture", 1'b1, 1'b1, 18, 20, 6, 3);
        #1 d = 1'b0;
        #1 check_point("high_change_leaves_both", 1'b1, 1'b1, 18, 20, 6, 3);
        #1 clk = 1'b0;
        #2 d = 1'b1;
        #1 check_point("second_low_q_hold", 1'b1, 1'b1, 26, 20, 8, 3);
        #1 clk = 1'b1;
        #1 check_point("same_value_adds_no_q_event", 1'b1, 1'b1, 26, 20, 8, 3);
        #1 d = 1'b0;
        #1 check_point("second_high_isolation", 1'b1, 1'b1, 26, 20, 8, 3);
        #1 clk = 1'b0;
        #2 d = 1'b1;
        #1 check_point("final_low_hold", 1'b1, 1'b1, 34, 20, 10, 3);
        #1 clk = 1'b1;
        #1 check_point("final_edge_keeps_history", 1'b1, 1'b1, 34, 20, 10, 3);

        if (errors == 0) begin
            $display("TEST_PASS checks=%0d errors=%0d final_time=%0t", checks, errors, $time);
            $finish;
        end else begin
            $display("TEST_FAIL checks=%0d errors=%0d final_time=%0t", checks, errors, $time);
            $fatal(1, "master/slave timestamp self-check failed");
        end
    end
endmodule
