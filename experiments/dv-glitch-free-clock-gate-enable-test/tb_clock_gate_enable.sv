`timescale 1ns/1ps

module tb_clock_gate_enable;
    reg clk;
    reg en;
    wire gclk_and;
    wire gclk_latch;

    string scenario;
    string vcd_path;
    integer scenario_id = -1;
    integer errors = 0;
    integer struct_and = 0;
    integer struct_latch = 0;
    integer wrong_reference = 0;

    integer and_rises = 0;
    integer and_falls = 0;
    integer and_lows = 0;
    integer latch_rises = 0;
    integer latch_falls = 0;
    integer latch_lows = 0;
    integer and_last_rise = 0;
    integer and_last_fall = 0;
    integer latch_last_rise = 0;
    integer latch_last_fall = 0;
    integer and_min_high = 999999;
    integer and_min_low = 999999;
    integer latch_min_high = 999999;
    integer latch_min_low = 999999;

    clock_gates dut (
        .clk(clk),
        .en(en),
        .gclk_and(gclk_and),
        .gclk_latch(gclk_latch)
    );

    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk;
    end

    function integer expected_edge(input integer output_id, input integer edge_id, input integer index);
        begin
            expected_edge = -1;
            case (scenario_id)
                0: begin
                    if (output_id == 0 && edge_id == 0 && index == 1) expected_edge = 10;
                    if (output_id == 0 && edge_id == 1 && index == 1) expected_edge = 15;
                    if (output_id == 1 && edge_id == 0 && index == 1) expected_edge = 10;
                    if (output_id == 1 && edge_id == 1 && index == 1) expected_edge = 20;
                end
                1: begin
                    if (output_id == 0 && edge_id == 0 && index == 1) expected_edge = 15;
                    if (output_id == 0 && edge_id == 0 && index == 2) expected_edge = 30;
                    if (output_id == 0 && edge_id == 1 && index == 1) expected_edge = 20;
                    if (output_id == 0 && edge_id == 1 && index == 2) expected_edge = 40;
                    if (output_id == 1 && edge_id == 0 && index == 1) expected_edge = 30;
                    if (output_id == 1 && edge_id == 1 && index == 1) expected_edge = 40;
                end
                2: begin
                    if (output_id == 0 && edge_id == 0 && index == 1) expected_edge = 12;
                    if (output_id == 0 && edge_id == 1 && index == 1) expected_edge = 16;
                end
                3: begin
                    if (edge_id == 0 && index == 1) expected_edge = 30;
                    if (edge_id == 1 && index == 1) expected_edge = 40;
                end
                4: begin
                    if (edge_id == 0 && index == 1) expected_edge = 10;
                    if (edge_id == 1 && index == 1) expected_edge = 20;
                end
            endcase
        end
    endfunction

    function integer expected_count(input integer output_id);
        begin
            case (scenario_id)
                0: expected_count = 1;
                1: expected_count = (output_id == 0) ? 2 : 1;
                2: expected_count = (output_id == 0) ? 1 : 0;
                default: expected_count = 1;
            endcase
        end
    endfunction

    function integer expected_min_high(input integer output_id);
        begin
            case (scenario_id)
                0: expected_min_high = (output_id == 0) ? 5 : 10;
                1: expected_min_high = (output_id == 0) ? 5 : 10;
                2: expected_min_high = (output_id == 0) ? 4 : -1;
                default: expected_min_high = 10;
            endcase
        end
    endfunction

    function integer expected_min_low(input integer output_id);
        begin
            case (scenario_id)
                0: expected_min_low = 10;
                1: expected_min_low = (output_id == 0) ? 10 : 30;
                2: expected_min_low = (output_id == 0) ? 12 : -1;
                3: expected_min_low = 30;
                default: expected_min_low = 10;
            endcase
        end
    endfunction

    function integer expected_struct_and;
        begin
            if (wrong_reference) begin
                expected_struct_and = 0;
            end else begin
                case (scenario_id)
                    0: expected_struct_and = 2;
                    1: expected_struct_and = 2;
                    2: expected_struct_and = 3;
                    default: expected_struct_and = 0;
                endcase
            end
        end
    endfunction

    task check_edge(input integer output_id, input integer edge_id, input integer index, input integer actual);
        integer expected;
        begin
            expected = expected_edge(output_id, edge_id, index);
            if (actual != expected) begin
                $display("CHECK_FAIL kind=edge output_id=%0d edge_id=%0d index=%0d expected_ns=%0d actual_ns=%0d",
                         output_id, edge_id, index, expected, actual);
                errors = errors + 1;
            end else begin
                $display("CHECK_PASS kind=edge output_id=%0d edge_id=%0d index=%0d time_ns=%0d",
                         output_id, edge_id, index, actual);
            end
        end
    endtask

    task structural_finding(input integer output_id, input string kind, input integer time_ns, input integer width_ns);
        begin
            if (output_id == 0)
                struct_and = struct_and + 1;
            else
                struct_latch = struct_latch + 1;
            if (output_id == 0)
                $display("STRUCT_FINDING output=and kind=%s time_ns=%0d width_ns=%0d", kind, time_ns, width_ns);
            else
                $display("STRUCT_FINDING output=latch kind=%s time_ns=%0d width_ns=%0d", kind, time_ns, width_ns);
        end
    endtask

    task check_clock_edge(input integer output_id, input integer time_ns);
        begin
            if (((time_ns - 10) % 20) != 0)
                structural_finding(output_id, "off_source_rise", time_ns, -1);
        end
    endtask

    task check_clock_fall(input integer output_id, input integer time_ns);
        begin
            if ((time_ns % 20) != 0)
                structural_finding(output_id, "off_source_fall", time_ns, -1);
        end
    endtask

    always @(posedge gclk_and) begin : record_and_rise
        integer now;
        integer start;
        integer width;
        if ($realtime > 0) begin
            now = $realtime;
            start = (and_rises == 0) ? 0 : and_last_fall;
            width = now - start;
            and_lows = and_lows + 1;
            if (width < and_min_low) and_min_low = width;
            $display("PULSE scenario=%s output=and level=low start_ns=%0d end_ns=%0d width_ns=%0d status=edge_closed",
                     scenario, start, now, width);
            and_rises = and_rises + 1;
            and_last_rise = now;
            check_edge(0, 0, and_rises, now);
            check_clock_edge(0, now);
        end
    end

    always @(negedge gclk_and) begin : record_and_fall
        integer now;
        integer width;
        if ($realtime > 0) begin
            now = $realtime;
            width = now - and_last_rise;
            and_falls = and_falls + 1;
            and_last_fall = now;
            if (width < and_min_high) and_min_high = width;
            $display("PULSE scenario=%s output=and level=high start_ns=%0d end_ns=%0d width_ns=%0d status=edge_closed",
                     scenario, and_last_rise, now, width);
            check_edge(0, 1, and_falls, now);
            check_clock_fall(0, now);
            if (width != 10)
                structural_finding(0, "high_width_not_10ns", now, width);
        end
    end

    always @(posedge gclk_latch) begin : record_latch_rise
        integer now;
        integer start;
        integer width;
        if ($realtime > 0) begin
            now = $realtime;
            start = (latch_rises == 0) ? 0 : latch_last_fall;
            width = now - start;
            latch_lows = latch_lows + 1;
            if (width < latch_min_low) latch_min_low = width;
            $display("PULSE scenario=%s output=latch level=low start_ns=%0d end_ns=%0d width_ns=%0d status=edge_closed",
                     scenario, start, now, width);
            latch_rises = latch_rises + 1;
            latch_last_rise = now;
            check_edge(1, 0, latch_rises, now);
            check_clock_edge(1, now);
            if (clk !== 1'b1 || dut.en_latched !== 1'b1) begin
                $display("CHECK_FAIL kind=latch_structure time_ns=%0d clk=%b en_latched=%b", now, clk, dut.en_latched);
                errors = errors + 1;
            end
        end
    end

    always @(negedge gclk_latch) begin : record_latch_fall
        integer now;
        integer width;
        if ($realtime > 0) begin
            now = $realtime;
            width = now - latch_last_rise;
            latch_falls = latch_falls + 1;
            latch_last_fall = now;
            if (width < latch_min_high) latch_min_high = width;
            $display("PULSE scenario=%s output=latch level=high start_ns=%0d end_ns=%0d width_ns=%0d status=edge_closed",
                     scenario, latch_last_rise, now, width);
            check_edge(1, 1, latch_falls, now);
            check_clock_fall(1, now);
            if (width != 10)
                structural_finding(1, "high_width_not_10ns", now, width);
            if (clk !== 1'b0) begin
                $display("CHECK_FAIL kind=latch_fall_not_source_fall time_ns=%0d clk=%b", now, clk);
                errors = errors + 1;
            end
        end
    end

    always @(dut.en_latched) begin
        if ($realtime > 0 && clk === 1'b1) begin
            $display("CHECK_FAIL kind=latch_changed_while_clk_high time_ns=%0t", $realtime);
            errors = errors + 1;
        end
    end

    task check_total(input string label, input integer actual, input integer expected);
        begin
            if (actual != expected) begin
                $display("CHECK_FAIL kind=total item=%s expected=%0d actual=%0d", label, expected, actual);
                errors = errors + 1;
            end
        end
    endtask

    task finish_checks;
        integer now;
        integer exp_and_min_high;
        integer exp_and_min_low;
        integer exp_latch_min_high;
        integer exp_latch_min_low;
        begin
            now = $realtime;
            if (gclk_and !== 1'b0 || gclk_latch !== 1'b0) begin
                $display("CHECK_FAIL kind=final_level and=%b latch=%b", gclk_and, gclk_latch);
                errors = errors + 1;
            end
            $display("PULSE scenario=%s output=and level=low start_ns=%0d end_ns=%0d width_ns=%0d status=window_open_excluded",
                     scenario, and_last_fall, now, now - and_last_fall);
            $display("PULSE scenario=%s output=latch level=low start_ns=%0d end_ns=%0d width_ns=%0d status=window_open_excluded",
                     scenario, latch_last_fall, now, now - latch_last_fall);

            check_total("and_rises", and_rises, expected_count(0));
            check_total("and_falls", and_falls, expected_count(0));
            check_total("latch_rises", latch_rises, expected_count(1));
            check_total("latch_falls", latch_falls, expected_count(1));

            exp_and_min_high = expected_min_high(0);
            exp_and_min_low = expected_min_low(0);
            exp_latch_min_high = expected_min_high(1);
            exp_latch_min_low = expected_min_low(1);
            if (and_rises == 0) and_min_high = -1;
            if (and_lows == 0) and_min_low = -1;
            if (latch_rises == 0) latch_min_high = -1;
            if (latch_lows == 0) latch_min_low = -1;
            check_total("and_min_high", and_min_high, exp_and_min_high);
            check_total("and_min_low", and_min_low, exp_and_min_low);
            check_total("latch_min_high", latch_min_high, exp_latch_min_high);
            check_total("latch_min_low", latch_min_low, exp_latch_min_low);
            check_total("and_structural_findings", struct_and, expected_struct_and());
            check_total("latch_structural_findings", struct_latch, 0);

            $display("SUMMARY scenario=%s output=and rises=%0d falls=%0d low_closed=%0d min_high_ns=%0d min_low_closed_ns=%0d",
                     scenario, and_rises, and_falls, and_lows, and_min_high, and_min_low);
            $display("SUMMARY scenario=%s output=latch rises=%0d falls=%0d low_closed=%0d min_high_ns=%0d min_low_closed_ns=%0d",
                     scenario, latch_rises, latch_falls, latch_lows, latch_min_high, latch_min_low);
            $display("STRUCT_SUMMARY output=and expected=%0d actual=%0d", expected_struct_and(), struct_and);
            $display("STRUCT_SUMMARY output=latch expected=0 actual=%0d", struct_latch);

            if (errors == 0) begin
                $display("TEST_PASS scenario=%s functional_errors=0 struct_and=%0d struct_latch=%0d",
                         scenario, struct_and, struct_latch);
                $finish;
            end else begin
                $fatal(1, "TEST_FAIL scenario=%s errors=%0d struct_and=%0d struct_latch=%0d",
                       scenario, errors, struct_and, struct_latch);
            end
        end
    endtask

    initial begin
        en = 1'b0;
        if (!$value$plusargs("SCENARIO=%s", scenario)) scenario = "high_fall";
        if (scenario == "high_fall") scenario_id = 0;
        else if (scenario == "high_rise") scenario_id = 1;
        else if (scenario == "high_pulse") scenario_id = 2;
        else if (scenario == "low_window") scenario_id = 3;
        else if (scenario == "stable_low") scenario_id = 4;
        wrong_reference = $test$plusargs("WRONG_REFERENCE");
        if ($value$plusargs("VCD=%s", vcd_path)) begin
            $dumpfile(vcd_path);
            $dumpvars(0, tb_clock_gate_enable);
        end
        $display("TEST_BEGIN scenario=%s wrong_reference=%0d timescale=1ns/1ps period_ns=20 high_ns=10",
                 scenario, wrong_reference);

        #2;
        case (scenario_id)
            0: begin
                en = 1'b1;
                #13 en = 1'b0;
                #21;
            end
            1: begin
                #13 en = 1'b1;
                #27;
            end
            2: begin
                #10 en = 1'b1;
                #4 en = 1'b0;
                #6;
            end
            3: begin
                #20 en = 1'b1;
                #4 en = 1'b0;
                #2 en = 1'b1;
                #14;
            end
            4: begin
                en = 1'b1;
                #22 en = 1'b0;
                #18;
            end
            default: begin
                $fatal(2, "TEST_FAIL unknown scenario=%s", scenario);
            end
        endcase
        finish_checks();
    end
endmodule
