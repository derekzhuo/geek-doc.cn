`timescale 1ps/1ps

module tb_async_release_sweep;
    reg clk = 1'b1;
    reg rst_n;
    reg d;
    wire q_a;
    wire q_b;

    integer leads [1:7];
    integer id;
    integer edge_ps;
    integer release_ps;
    integer lead_ps;
    integer errors = 0;
    integer checks = 0;
    integer failed_vectors = 0;
    integer vector_errors_before;
    integer exit_a;
    integer exit_b;
    integer csv;
    reg exp_a;
    reg exp_b;
    reg target_a;
    reg target_b;
    reg target_exp_a;
    reg target_exp_b;
    string class_name;
    string verdict;
    string actual_a_text;
    string actual_b_text;
    string expected_a_text;
    string expected_b_text;

    teaching_async_release_ff #(.WINDOW_PS(2000), .OFFSET_PS(0)) dut_a (
        .clk(clk), .rst_n(rst_n), .d(d), .q(q_a)
    );
    teaching_async_release_ff #(.WINDOW_PS(2500), .OFFSET_PS(500)) dut_b (
        .clk(clk), .rst_n(rst_n), .d(d), .q(q_b)
    );

    initial begin
        forever #5000 clk = ~clk;
    end

    task automatic check_value(
        input reg actual,
        input reg expected,
        input string register_name,
        input string phase_name
    );
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("MISMATCH id=%0d register=%s phase=%s expected=%b actual=%b",
                         id, register_name, phase_name, expected, actual);
            end
        end
    endtask

    initial begin
        leads[1] = 5000;
        leads[2] = 3500;
        leads[3] = 3000;
        leads[4] = 2500;
        leads[5] = 2000;
        leads[6] = 1500;
        leads[7] = 500;
        d = 1'b0;
        rst_n = 1'b1;
        #1000 rst_n = 1'b0;

`ifdef BUG_IGNORE_RELEASE_WINDOW
        csv = $fopen("results/fault.csv", "w");
`elsif RECOVERY_RUN
        csv = $fopen("results/recovery.csv", "w");
`else
        csv = $fopen("results/normal.csv", "w");
`endif
        if (csv == 0)
            $fatal(1, "cannot open CSV output");
        $fdisplay(csv, "id,release_ps,edge_ps,lead_ps,class,expected_a,q_a,expected_b,q_b,exit_a,exit_b,delta_cycles,verdict");
        $display("CONFIG window_a_ps=2000 offset_a_ps=0 window_b_ps=2500 offset_b_ps=500 vectors=7");

        for (id = 1; id <= 7; id = id + 1) begin
            edge_ps = 20000 + (id - 1) * 30000;
            lead_ps = leads[id];
            release_ps = edge_ps - lead_ps;
            exp_a = (lead_ps >= 2000) ? 1'b1 : 1'bx;
            exp_b = (lead_ps >= 3000) ? 1'b1 : 1'bx;
            exit_a = (lead_ps >= 2000) ? 0 : 1;
            exit_b = (lead_ps >= 3000) ? 0 : 1;
            if (lead_ps == 2000)
                class_name = "A_BOUNDARY_B_LATE";
            else if (lead_ps == 3000)
                class_name = "B_BOUNDARY";
            else if (lead_ps > 3000)
                class_name = "BOTH_SAFE";
            else if (lead_ps > 2000)
                class_name = "B_LATE";
            else
                class_name = "BOTH_LATE";

            #(edge_ps - 10000 - $time);
            rst_n = 1'b0;
            d = 1'b1;
            #(release_ps - $time);
            rst_n = 1'b1;
            #(edge_ps + 1000 - $time);
            vector_errors_before = errors;
            target_a = q_a;
            target_b = q_b;
            target_exp_a = exp_a;
            target_exp_b = exp_b;
            check_value(target_a, target_exp_a, "A", "release_edge");
            check_value(target_b, target_exp_b, "B", "release_edge");

            #(edge_ps + 11000 - $time);
            check_value(q_a, 1'b1, "A", "next_edge");
            check_value(q_b, 1'b1, "B", "next_edge");
            verdict = (errors == vector_errors_before) ? "PASS" : "FAIL";
            actual_a_text = (target_a === 1'bx) ? "x" : ((target_a === 1'b1) ? "1" : "0");
            actual_b_text = (target_b === 1'bx) ? "x" : ((target_b === 1'b1) ? "1" : "0");
            expected_a_text = (target_exp_a === 1'bx) ? "x" : "1";
            expected_b_text = (target_exp_b === 1'bx) ? "x" : "1";
            $display("VECTOR id=%0d release_ps=%0d edge_ps=%0d lead_ps=%0d class=%s exp_a=%s q_a=%s exp_b=%s q_b=%s exit_a=%0d exit_b=%0d delta=%0d verdict=%s",
                     id, release_ps, edge_ps, lead_ps, class_name,
                     expected_a_text, actual_a_text, expected_b_text, actual_b_text,
                     exit_a, exit_b, exit_b - exit_a, verdict);
            $fdisplay(csv, "%0d,%0d,%0d,%0d,%s,%s,%s,%s,%s,%0d,%0d,%0d,%s",
                      id, release_ps, edge_ps, lead_ps, class_name,
                      expected_a_text, actual_a_text, expected_b_text, actual_b_text,
                      exit_a, exit_b, exit_b - exit_a, verdict);
            if (errors != vector_errors_before)
                failed_vectors = failed_vectors + 1;
        end
        $fclose(csv);
        if (errors == 0) begin
            $display("TEST_PASS checks=%0d errors=0 failed_vectors=0 vectors=7", checks);
            $finish(0);
        end else begin
            $display("TEST_FAIL checks=%0d errors=%0d failed_vectors=%0d vectors=7", checks, errors, failed_vectors);
            $finish_and_return(1);
        end
    end
endmodule
