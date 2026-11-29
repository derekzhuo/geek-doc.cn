`timescale 1ps/1ps

module tb_reset_tree_sweep;
    reg clk = 1'b1;
    reg rst_n;
    reg d;
    wire q_direct;
    wire q_one;
    wire q_two;

    integer leads [1:5];
    integer id;
    integer beat;
    integer edge_ps;
    integer release_ps;
    integer lead_ps;
    integer errors = 0;
    integer checks = 0;
    integer failed_vectors = 0;
    integer vector_errors_before;
    integer exit_direct;
    integer exit_one;
    integer exit_two;
    integer csv;
    reg exp_direct;
    reg exp_one;
    reg exp_two;
    reg target_direct;
    reg target_one;
    reg target_two;
    string class_name;
    string verdict;
    string actual_direct_text;
    string actual_one_text;
    string actual_two_text;

    reset_tree_direct dut_direct (
        .clk(clk), .rst_n(rst_n), .d(d), .q(q_direct)
    );
    reset_tree_one dut_one (
        .clk(clk), .rst_n(rst_n), .d(d), .q(q_one)
    );
    reset_tree_two dut_two (
        .clk(clk), .rst_n(rst_n), .d(d), .q(q_two)
    );

    initial begin
        forever #5000 clk = ~clk;
    end

    task automatic check_value(
        input reg actual,
        input reg expected,
        input string variant_name,
        input string phase_name
    );
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("MISMATCH id=%0d variant=%s phase=%s expected=%b actual=%b",
                         id, variant_name, phase_name, expected, actual);
            end
        end
    endtask

    function automatic reg expected_at_beat(
        input integer variant,
        input integer sample_beat,
        input integer lead
    );
        integer exit_beat;
        reg window_hit;
        begin
            window_hit = (lead < 2000);
            exit_beat = variant + window_hit;
            if (sample_beat < exit_beat - 1)
                expected_at_beat = 1'b0;
            else if (sample_beat == exit_beat - 1)
                expected_at_beat = window_hit ? 1'bx : ((variant == 0) ? 1'b1 : 1'b0);
            else
                expected_at_beat = 1'b1;
        end
    endfunction

    initial begin
        leads[1] = 5000;
        leads[2] = 3000;
        leads[3] = 2000;
        leads[4] = 1500;
        leads[5] = 500;
        d = 1'b0;
        rst_n = 1'b1;
        #1000 rst_n = 1'b0;

`ifdef BUG_ONE_STAGE_ONLY
        csv = $fopen("results/fault.csv", "w");
`elsif RECOVERY_RUN
        csv = $fopen("results/recovery.csv", "w");
`else
        csv = $fopen("results/normal.csv", "w");
`endif
        if (csv == 0)
            $fatal(1, "cannot open CSV output");
        $fdisplay(csv, "id,release_ps,edge_ps,lead_ps,class,direct_sync_stages,one_sync_stages,two_sync_stages,direct_target,one_target,two_target,direct_exit,one_exit,two_exit,verdict");
        $display("CONFIG release_window_ps=2000 clock_period_ps=10000 vectors=5 assertion_checks=3 beat_checks=12");
        $display("STRUCT variant=direct class=DIRECT_ASYNC_RELEASE sync_stages=0 reset_endpoints=u_out.rst_n downstream=u_out.q");
        $display("STRUCT variant=one class=ONE_STAGE_SYNC sync_stages=1 reset_endpoints=u_sync.rst_n,u_out.rst_n downstream=u_out.q");
`ifdef BUG_ONE_STAGE_ONLY
        $display("STRUCT variant=two class=ONE_STAGE_SYNC sync_stages=1 reset_endpoints=u_sync.rst_n,u_out.rst_n downstream=u_out.q");
`else
        $display("STRUCT variant=two class=TWO_STAGE_SYNC sync_stages=2 reset_endpoints=u_sync.rst_n,u_meta.rst_n,u_out.rst_n downstream=u_out.q");
`endif

        for (id = 1; id <= 5; id = id + 1) begin
            edge_ps = 20000 + (id - 1) * 50000;
            lead_ps = leads[id];
            release_ps = edge_ps - lead_ps;
            class_name = (lead_ps < 2000) ? "RELEASE_WINDOW" : "SAFE";
            exit_direct = (lead_ps < 2000) ? 1 : 0;
            exit_one = (lead_ps < 2000) ? 2 : 1;
            exit_two = (lead_ps < 2000) ? 3 : 2;

            #(edge_ps - 10000 - $time);
            rst_n = 1'b0;
            d = 1'b1;
            #1;
            vector_errors_before = errors;
            check_value(q_direct, 1'b0, "direct", "async_assert");
            check_value(q_one, 1'b0, "one", "async_assert");
            check_value(q_two, 1'b0, "two", "async_assert");

            #(release_ps - $time);
            rst_n = 1'b1;
            for (beat = 0; beat <= 3; beat = beat + 1) begin
                #(edge_ps + beat * 10000 + 1000 - $time);
                exp_direct = expected_at_beat(0, beat, lead_ps);
                exp_one = expected_at_beat(1, beat, lead_ps);
                exp_two = expected_at_beat(2, beat, lead_ps);
                if (beat == 0) begin
                    target_direct = q_direct;
                    target_one = q_one;
                    target_two = q_two;
                end
                check_value(q_direct, exp_direct, "direct", $sformatf("beat_%0d", beat));
                check_value(q_one, exp_one, "one", $sformatf("beat_%0d", beat));
                check_value(q_two, exp_two, "two", $sformatf("beat_%0d", beat));
            end
            verdict = (errors == vector_errors_before) ? "PASS" : "FAIL";
            actual_direct_text = (target_direct === 1'bx) ? "x" : ((target_direct === 1'b1) ? "1" : "0");
            actual_one_text = (target_one === 1'bx) ? "x" : ((target_one === 1'b1) ? "1" : "0");
            actual_two_text = (target_two === 1'bx) ? "x" : ((target_two === 1'b1) ? "1" : "0");
            $display("VECTOR id=%0d release_ps=%0d edge_ps=%0d lead_ps=%0d class=%s direct_stages=0 one_stages=1 two_stages=%0d direct_target=%s one_target=%s two_target=%s direct_exit=%0d one_exit=%0d two_exit=%0d verdict=%s",
                     id, release_ps, edge_ps, lead_ps, class_name,
`ifdef BUG_ONE_STAGE_ONLY
                     1,
`else
                     2,
`endif
                     actual_direct_text, actual_one_text, actual_two_text,
                     exit_direct, exit_one, exit_two, verdict);
            $fdisplay(csv, "%0d,%0d,%0d,%0d,%s,0,1,%0d,%s,%s,%s,%0d,%0d,%0d,%s",
                      id, release_ps, edge_ps, lead_ps, class_name,
`ifdef BUG_ONE_STAGE_ONLY
                      1,
`else
                      2,
`endif
                      actual_direct_text, actual_one_text, actual_two_text,
                      exit_direct, exit_one, exit_two, verdict);
            if (errors != vector_errors_before)
                failed_vectors = failed_vectors + 1;
        end
        $fclose(csv);
        if (errors == 0) begin
            $display("TEST_PASS checks=%0d errors=0 failed_vectors=0 vectors=5", checks);
            $finish(0);
        end else begin
            $display("TEST_FAIL checks=%0d errors=%0d failed_vectors=%0d vectors=5", checks, errors, failed_vectors);
            $finish_and_return(1);
        end
    end
endmodule
