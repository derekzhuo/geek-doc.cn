`timescale 1ns/1ps

module tb_dff_sampling;
    reg clk;
    reg d;
    wire q;

    integer checks;
    integer errors;
    integer edge_count;
    integer q_events;
    time last_q_event_time;
    reg last_q_event_value;

    dff_sampling dut (
        .clk(clk),
        .d(d),
        .q(q)
    );

    always @(posedge clk) begin
        edge_count = edge_count + 1;
        $display("CLK_EDGE count=%0d time=%0t d_at_active=%0b",
                 edge_count, $time, d);
    end

    always @(q) begin
        q_events = q_events + 1;
        last_q_event_time = $time;
        last_q_event_value = q;
        $display("Q_EVENT id=%0d time=%0t q=%0b",
                 q_events, $time, q);
    end

    task automatic check_point(
        input string name,
        input reg expected_q,
        input integer expected_edges,
        input integer expected_events,
        input time expected_event_time
    );
        begin
            checks = checks + 1;
            if ((q !== expected_q) ||
                (edge_count !== expected_edges) ||
                (q_events !== expected_events) ||
                (last_q_event_time !== expected_event_time) ||
                (last_q_event_value !== expected_q)) begin
                errors = errors + 1;
                $display("CHECK id=%0d name=%s time=%0t expected_q=%0b actual_q=%0b expected_edges=%0d actual_edges=%0d expected_events=%0d actual_events=%0d expected_event_time=%0t actual_event_time=%0t verdict=FAIL",
                         checks, name, $time, expected_q, q,
                         expected_edges, edge_count,
                         expected_events, q_events,
                         expected_event_time, last_q_event_time);
            end else begin
                $display("CHECK id=%0d name=%s time=%0t expected_q=%0b actual_q=%0b expected_edges=%0d actual_edges=%0d expected_events=%0d actual_events=%0d expected_event_time=%0t actual_event_time=%0t verdict=PASS",
                         checks, name, $time, expected_q, q,
                         expected_edges, edge_count,
                         expected_events, q_events,
                         expected_event_time, last_q_event_time);
            end
        end
    endtask

    initial begin
        $timeformat(-9, 0, " ns", 10);
`ifdef BUG_SAMPLE_NEGEDGE
        $dumpfile("results/fault.vcd");
`else
        $dumpfile("results/normal.vcd");
`endif
        $dumpvars(0, tb_dff_sampling);

        clk = 1'b0;
        d = 1'b0;
        checks = 0;
        errors = 0;
        edge_count = 0;
        q_events = 0;
        last_q_event_time = 0;
        last_q_event_value = 1'bx;

        // Stable before the edge: D=1 at 2 ns, first rising edge at 5 ns.
        #2 d = 1'b1;
        $display("DRIVE mode=before_edge time=%0t d=%0b", $time, d);
        #3 clk = 1'b1;
        #1 check_point("before_edge_capture", 1'b1, 1, 1, 5);
        #4 clk = 1'b0;

        // Same simulation time: the TB schedules D=0 in the NBA region.
        #5 clk = 1'b1;
        d <= 1'b0;
        $strobe("SAME_EDGE_STROBE time=%0t d_after_nba=%0b q_after_nba=%0b",
                $time, d, q);
        #1 check_point("same_edge_nba_old_sample", 1'b1, 2, 1, 5);
        #4 clk = 1'b0;

        // The value scheduled at 15 ns is visible to the next rising edge.
        #5 clk = 1'b1;
        #1 check_point("same_edge_value_next_capture", 1'b0, 3, 2, 25);
        #4 clk = 1'b0;

        // After the edge: D changes at 36 ns, one ns after the 35 ns edge.
        #5 clk = 1'b1;
        #1 d = 1'b1;
        $display("DRIVE mode=after_edge time=%0t d=%0b", $time, d);
        #1 check_point("after_edge_holds_until_next", 1'b0, 4, 2, 25);
        #3 clk = 1'b0;
        #5 clk = 1'b1;
        #1 check_point("after_edge_next_capture", 1'b1, 5, 3, 45);
        #4 clk = 1'b0;

        // Race-free for this DUT: change D on the opposite edge.
        d = 1'b0;
        $display("DRIVE mode=opposite_edge time=%0t d=%0b", $time, d);
        #1 check_point("opposite_edge_no_early_capture", 1'b1, 5, 3, 45);
        #4 clk = 1'b1;
        #1 check_point("opposite_edge_next_capture", 1'b0, 6, 4, 55);
        #4 clk = 1'b0;
        #1;

        if (errors == 0) begin
            $display("TEST_PASS checks=%0d errors=%0d final_edges=%0d final_q_events=%0d final_time=%0t",
                     checks, errors, edge_count, q_events, $time);
            $finish;
        end else begin
            $display("TEST_FAIL checks=%0d errors=%0d final_edges=%0d final_q_events=%0d final_time=%0t",
                     checks, errors, edge_count, q_events, $time);
            $fatal(1, "sampling schedule self-check failed");
        end
    end
endmodule
