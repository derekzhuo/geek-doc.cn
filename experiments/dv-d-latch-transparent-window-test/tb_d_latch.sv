`timescale 1ns/1ps

module tb_d_latch;
    reg d;
    reg en;
    wire q;

    integer checks;
    integer errors;
    integer q_events;
    time last_q_event_time;
    reg last_q_event_value;
    string vcd_file;

    d_latch dut (
        .d  (d),
        .en (en),
        .q  (q)
    );

    always @(q) begin
        q_events = q_events + 1;
        last_q_event_time = $time;
        last_q_event_value = q;
        $display("Q_EVENT id=%0d time=%0t q=%0b", q_events, $time, q);
    end

    task automatic expect_q;
        input string name;
        input time expected_event_time;
        input reg expected_q;
        input integer expected_events;
        begin
            checks = checks + 1;
            if ((q !== expected_q) ||
                (last_q_event_time !== expected_event_time) ||
                (last_q_event_value !== expected_q) ||
                (q_events !== expected_events)) begin
                errors = errors + 1;
                $display("CHECK id=%0d name=%0s check_time=%0t expected_event_time=%0t last_q_event_time=%0t expected_q=%0b actual_q=%0b expected_events=%0d actual_events=%0d verdict=FAIL",
                         checks, name, $time, expected_event_time,
                         last_q_event_time, expected_q, q,
                         expected_events, q_events);
            end else begin
                $display("CHECK id=%0d name=%0s check_time=%0t expected_event_time=%0t last_q_event_time=%0t expected_q=%0b actual_q=%0b expected_events=%0d actual_events=%0d verdict=PASS",
                         checks, name, $time, expected_event_time,
                         last_q_event_time, expected_q, q,
                         expected_events, q_events);
            end
        end
    endtask

    initial begin
        $timeformat(-9, 0, "", 10);
        if (!$value$plusargs("VCD=%s", vcd_file))
            vcd_file = "results/normal.vcd";
        $dumpfile(vcd_file);
        $dumpvars(0, tb_d_latch);

        checks = 0;
        errors = 0;
        q_events = 0;
        last_q_event_time = -1;
        last_q_event_value = 1'bx;
        en = 1'b1;
        d = 1'b0;

        #2;
        expect_q("open_initial", 0, 1'b0, 1);

        d = 1'b1;
        #1;
        expect_q("open_follow", 2, 1'b1, 2);

        #1;
        en = 1'b0;
        #1;
        expect_q("close_hold", 2, 1'b1, 2);

        #1;
        d = 1'b0;
        #1;
        expect_q("closed_change", 2, 1'b1, 2);

        #1;
        en = 1'b1;
        #1;
        expect_q("reopen_follow", 8, 1'b0, 3);

        d = 1'b1;
        #1;
        expect_q("before_close", 9, 1'b1, 4);

        en = 1'b0;
        #1;
        expect_q("close_boundary", 9, 1'b1, 4);

        d = 1'b0;
        #1;
        expect_q("after_close", 9, 1'b1, 4);

        en = 1'b1;
        #1;
        expect_q("reopen_capture", 12, 1'b0, 5);

        d = 1'b1;
        #1;
        expect_q("open_again", 13, 1'b1, 6);

        en = 1'b0;
        #1;
        d = 1'b0;
        #1;
        expect_q("final_hold", 13, 1'b1, 6);

        if (errors == 0) begin
            $display("TEST_PASS checks=%0d errors=%0d final_time=%0t", checks, errors, $time);
            $finish;
        end else begin
            $display("TEST_FAIL checks=%0d errors=%0d final_time=%0t", checks, errors, $time);
            $fatal(1, "timestamp self-check failed");
        end
    end
endmodule
