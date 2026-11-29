`timescale 1ns/1ps

module tb_hold_window;
    localparam real HOLD_LIMIT_PS = 2000.0;

    logic clk;
    logic d;
    logic q;
    real  last_edge_ps;
    bit   edge_valid;
    int   hold_events;
    int   unexpected;
    int   offsets[0:5];
    int   csv_fd;
    string csv_path;

    teaching_ff dut (.clk(clk), .d(d), .q(q));

    always @(posedge clk) begin
        last_edge_ps = $realtime / 1ps;
        edge_valid   = 1'b1;
    end

    // Deliberately monitors only changes strictly after the active edge.
    // The exact 2000 ps endpoint is outside this teaching window.
    always @(d) begin
`ifndef FAULT_HOLD_BLIND
        if (edge_valid && ($realtime / 1ps > last_edge_ps) &&
            ($realtime / 1ps < last_edge_ps + HOLD_LIMIT_PS))
            hold_events++;
`endif
    end

    task automatic run_case(input int id, input int offset_ps);
        time edge_ps;
        int events_before;
        logic before_d;
        logic expected_hold;
        logic observed_hold;
        logic functional_ok;
        logic case_ok;
        begin
            // Alternate the captured value so a stuck-Q fault could not hide.
            before_d = id[0];
            d   = before_d;
            clk = 1'b0;
            #5ns;

            events_before = hold_events;
            clk     = 1'b1;
            edge_ps = $time;

            #(offset_ps * 1ps);
            d = ~before_d;
            #1ps;

            functional_ok = (q === before_d);
            observed_hold = (hold_events != events_before);
            expected_hold = (offset_ps > 0) && (offset_ps < 2000);
            case_ok       = functional_ok && (observed_hold === expected_hold);
            if (!case_ok)
                unexpected++;

            $display("CASE id=%0d offset_ps=%0d edge_ps=%0d change_ps=%0d expected_hold=%s observed_hold=%s events=%0d q=%0b expected_q=%0b verdict=%s",
                     id, offset_ps, edge_ps / 1ps, edge_ps / 1ps + offset_ps,
                     expected_hold ? "VIOLATION" : "CLEAR",
                     observed_hold ? "VIOLATION" : "CLEAR",
                     hold_events - events_before, q, before_d,
                     case_ok ? "PASS" : "FAIL");
            $fdisplay(csv_fd, "%0d,%0b,%0b,%0d,2000,%s,%s,%0d,%0b,%0b,%s",
                      id, before_d, ~before_d, offset_ps,
                      expected_hold ? "VIOLATION" : "CLEAR",
                      observed_hold ? "VIOLATION" : "CLEAR",
                      hold_events - events_before, q, before_d,
                      case_ok ? "PASS" : "FAIL");

            // Finish the clock high phase at edge+4 ns, then leave a long gap.
            #((3999 - offset_ps) * 1ps);
            clk = 1'b0;
            #6ns;
        end
    endtask

    initial begin
        clk         = 1'b0;
        d           = 1'b0;
        edge_valid  = 1'b0;
        hold_events = 0;
        unexpected  = 0;
        offsets[0]  = 500;
        offsets[1]  = 1000;
        offsets[2]  = 1500;
        offsets[3]  = 2000;
        offsets[4]  = 2500;
        offsets[5]  = 3000;

        if (!$value$plusargs("csv=%s", csv_path))
            csv_path = "results/normal.csv";
        csv_fd = $fopen(csv_path, "w");
        if (csv_fd == 0)
            $fatal(1, "Cannot open CSV %s", csv_path);
        $fdisplay(csv_fd, "case_id,d_before,d_after,offset_ps,hold_limit_ps,expected_hold,observed_hold,hold_events,q,expected_q,case_verdict");

        $display("MODEL ideal_posedge_capture HOLD_LIMIT_PS=2000 STRICT_INTERVAL=0<delta<2000");
        for (int i = 0; i < 6; i++)
            run_case(i + 1, offsets[i]);

        $display("SUMMARY cases=6 expected_hold_violations=3 observed_hold_violations=%0d unexpected=%0d",
                 hold_events, unexpected);
        $fclose(csv_fd);

        if ((unexpected == 0) && (hold_events == 3)) begin
            $display("TEST_PASS normal oracle agrees with all six directed vectors");
            $finish;
        end else begin
            $fatal(1, "TEST_FAIL expected 3 classified hold events and no unexpected results");
        end
    end
endmodule
