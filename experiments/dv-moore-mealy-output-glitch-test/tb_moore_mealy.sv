`timescale 1ns/1ps

module tb_moore_mealy;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic req = 1'b0;
    logic done = 1'b0;
    logic moore_busy;
    logic mealy_busy;
    integer checks = 0;
    integer errors = 0;
    integer moore_events = 0;
    integer mealy_events = 0;
    integer state_events = 0;
    integer moore_off_edge = 0;
    integer mealy_off_edge = 0;
    integer now_ns;

    always #5 clk = ~clk;

    fsm_outputs #(.MEALY(1'b0)) moore_dut (
        .clk(clk), .rst_n(rst_n), .req(req), .done(done), .busy(moore_busy)
    );
    fsm_outputs #(.MEALY(1'b1)) mealy_dut (
        .clk(clk), .rst_n(rst_n), .req(req), .done(done), .busy(mealy_busy)
    );

    task automatic check_value(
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

    function automatic integer expected_moore_time(input integer index);
        case (index)
            1: expected_moore_time = 25;
            2: expected_moore_time = 35;
            3: expected_moore_time = 45;
            4: expected_moore_time = 55;
            5: expected_moore_time = 65;
            6: expected_moore_time = 75;
            default: expected_moore_time = -1;
        endcase
    endfunction

    function automatic integer expected_moore_value(input integer index);
        if ((index >= 1) && (index <= 6))
            expected_moore_value = (index % 2) == 1 ? 1 : 0;
        else
            expected_moore_value = -1;
    endfunction

    function automatic integer expected_mealy_time(input integer index);
        case (index)
            1: expected_mealy_time = 16;
            2: expected_mealy_time = 18;
            3: expected_mealy_time = 20;
            4: expected_mealy_time = 22;
            5: expected_mealy_time = 24;
            6: expected_mealy_time = 30;
            7: expected_mealy_time = 32;
            8: expected_mealy_time = 34;
            9: expected_mealy_time = 38;
            10: expected_mealy_time = 50;
            11: expected_mealy_time = 56;
            12: expected_mealy_time = 70;
            default: expected_mealy_time = -1;
        endcase
    endfunction

    function automatic integer expected_state_time(input integer index);
        case (index)
            1: expected_state_time = 25;
            2: expected_state_time = 35;
            3: expected_state_time = 45;
            4: expected_state_time = 55;
            5: expected_state_time = 65;
            6: expected_state_time = 75;
            default: expected_state_time = -1;
        endcase
    endfunction

    function automatic integer is_clock_edge(input integer time_ns);
        is_clock_edge = ((time_ns >= 5) && (((time_ns - 5) % 10) == 0));
    endfunction

    always @(moore_busy) begin
        if (rst_n) begin
            now_ns = $rtoi($realtime);
            moore_events = moore_events + 1;
            if (!is_clock_edge(now_ns))
                moore_off_edge = moore_off_edge + 1;
            $display("OUTPUT_EVENT impl=moore index=%0d time_ns=%0d value=%0d state=%0d req=%0d done=%0d off_edge=%0d",
                     moore_events, now_ns, moore_busy, moore_dut.state,
                     req, done, !is_clock_edge(now_ns));
            check_value($sformatf("moore_event_%0d_time_ns", moore_events),
                        now_ns, expected_moore_time(moore_events));
            check_value($sformatf("moore_event_%0d_value", moore_events),
                        moore_busy, expected_moore_value(moore_events));
        end
    end

    always @(mealy_busy) begin
        if (rst_n) begin
            now_ns = $rtoi($realtime);
            mealy_events = mealy_events + 1;
            if (!is_clock_edge(now_ns))
                mealy_off_edge = mealy_off_edge + 1;
            $display("OUTPUT_EVENT impl=mealy index=%0d time_ns=%0d value=%0d state=%0d req=%0d done=%0d off_edge=%0d",
                     mealy_events, now_ns, mealy_busy, mealy_dut.state,
                     req, done, !is_clock_edge(now_ns));
            check_value($sformatf("mealy_event_%0d_time_ns", mealy_events),
                        now_ns, expected_mealy_time(mealy_events));
            check_value($sformatf("mealy_event_%0d_value", mealy_events),
                        mealy_busy, (mealy_events % 2) == 1 ? 1 : 0);
        end
    end

    always @(moore_dut.state or mealy_dut.state) begin
        if (rst_n) begin
            #0;
            now_ns = $rtoi($realtime);
            state_events = state_events + 1;
            $display("STATE_EVENT index=%0d time_ns=%0d moore_state=%0d mealy_state=%0d req=%0d done=%0d",
                     state_events, now_ns, moore_dut.state, mealy_dut.state, req, done);
            check_value($sformatf("state_event_%0d_time_ns", state_events),
                        now_ns, expected_state_time(state_events));
            check_value($sformatf("state_event_%0d_moore_value", state_events),
                        moore_dut.state, (state_events % 2) == 1 ? 1 : 0);
            check_value($sformatf("state_event_%0d_mealy_value", state_events),
                        mealy_dut.state, (state_events % 2) == 1 ? 1 : 0);
        end
    end

    always @(req) begin
        if (rst_n)
            $display("INPUT_EVENT signal=req time_ns=%0d value=%0d", $rtoi($realtime), req);
    end

    always @(done) begin
        if (rst_n)
            $display("INPUT_EVENT signal=done time_ns=%0d value=%0d", $rtoi($realtime), done);
    end

    task automatic set_req(input logic value);
        begin
            req = value;
            #1;
        end
    endtask

    task automatic set_done(input logic value);
        begin
            done = value;
            #1;
        end
    endtask

    initial begin
        $display("TEST_BEGIN contract=busy_request_window timescale=1ns/1ps");
        #12;
        rst_n = 1'b1;
        #1;
        check_value("moore_reset_busy", moore_busy, 0);
        check_value("mealy_reset_busy", mealy_busy, 0);

        #3;  set_req(1'b1);       // 16 ns: Mealy asserts between edges
        #1;  set_req(1'b0);       // 18 ns
        #1;  set_req(1'b1);       // 20 ns
        #1;  set_req(1'b0);       // 22 ns
        #1;  set_req(1'b1);       // 24 ns: held for the 25 ns edge
        #1;  set_req(1'b0);       // 26 ns
        #3;  set_done(1'b1);      // 30 ns: Mealy deasserts between edges
        #1;  set_done(1'b0);      // 32 ns
        #1;  set_done(1'b1);      // 34 ns: held for the 35 ns edge
        #1;  set_done(1'b0);      // 36 ns
        #1;  set_req(1'b1);       // 38 ns: held for the 45 ns edge
        #11;
        done = 1'b1;              // 50 ns: finish the second request
        req = 1'b0;
        #1;
        #5;
        done = 1'b0;              // 56 ns: a new request starts between edges
        req = 1'b1;
        #1;
        #9;  set_req(1'b0);       // 66 ns: avoid reassertion after the 75 ns edge
        #3;  set_done(1'b1);      // 70 ns: held for the 75 ns edge
        #5;
        done = 1'b0;              // 76 ns: close the stimulus window
        req = 1'b0;
        #4;

        check_value("state_event_count", state_events, 6);
        check_value("moore_event_count", moore_events, 6);
        check_value("mealy_event_count", mealy_events, 12);
        check_value("moore_off_edge_events", moore_off_edge, 0);
        check_value("mealy_off_edge_events", mealy_off_edge, 12);

        if (errors == 0) begin
            $display("TEST_PASS checks=%0d errors=%0d", checks, errors);
            $finish;
        end else begin
            $display("TEST_FAIL checks=%0d errors=%0d", checks, errors);
            $fatal(1, "output contract violation");
        end
    end
endmodule
