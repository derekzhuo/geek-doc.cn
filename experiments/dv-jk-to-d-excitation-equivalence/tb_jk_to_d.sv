`timescale 1ns/1ps

module tb_jk_to_d;
    logic clk;
    logic rst_n;
    logic set_n;
    logic d;
    logic j_direct;
    logic k_direct;
    logic j_converted;
    logic k_converted;
    logic q_d;
    logic q_jk;
    logic q_converted;

    int failures = 0;
    int conversion_mismatches = 0;
    int truth_checks = 0;
    int jk_clock_checks = 0;
    int legal_vectors = 0;
    int illegal_vectors = 0;
    int d_checks = 0;
    int conversion_checks = 0;
    int csv_fd;
    string csv_path;
    logic first_failure_seen = 0;
    logic first_q;
    logic first_d;

    d_ff_ref reference_d (
        .clk(clk), .rst_n(rst_n), .set_n(set_n), .d(d), .q(q_d)
    );
    jk_ff direct_jk (
        .clk(clk), .rst_n(rst_n), .set_n(set_n),
        .j(j_direct), .k(k_direct), .q(q_jk)
    );
    jk_ff converted_jk (
        .clk(clk), .rst_n(rst_n), .set_n(set_n),
        .j(j_converted), .k(k_converted), .q(q_converted)
    );

    // The conversion under test is J=D, K=not D.
    assign j_converted = d;
`ifdef FAULT_K_NOT_INVERTED
    assign k_converted = d;
`else
    assign k_converted = ~d;
`endif

    function automatic logic jk_truth(input logic q, input logic j, input logic k);
        begin
            case ({q, j, k})
                3'b000: jk_truth = 1'b0;
                3'b001: jk_truth = 1'b0;
                3'b010: jk_truth = 1'b1;
                3'b011: jk_truth = 1'b1;
                3'b100: jk_truth = 1'b1;
                3'b101: jk_truth = 1'b0;
                3'b110: jk_truth = 1'b1;
                3'b111: jk_truth = 1'b0;
            endcase
        end
    endfunction

    function automatic logic jk_equation(input logic q, input logic j, input logic k);
        jk_equation = (j & ~q) | (~k & q);
    endfunction

    task automatic note_failure(input logic q, input logic target_d);
        begin
            failures++;
            if (!first_failure_seen) begin
                first_failure_seen = 1'b1;
                first_q = q;
                first_d = target_d;
            end
        end
    endtask

    task automatic prepare_state(input logic state);
        begin
            clk = 1'b0;
            rst_n = 1'b1;
            set_n = 1'b1;
            #1ns;
            if (state)
                set_n = 1'b0;
            else
                rst_n = 1'b0;
            #1ns;
            rst_n = 1'b1;
            set_n = 1'b1;
            #1ns;
        end
    endtask

    task automatic run_combination(
        input logic q,
        input logic target_d,
        input logic j,
        input logic k
    );
        logic expected_jk;
        logic legal;
        logic row_ok;
        begin
            expected_jk = jk_truth(q, j, k);
            legal = (expected_jk == target_d);
            d = target_d;
            j_direct = j;
            k_direct = k;
            prepare_state(q);
            #1ns clk = 1'b1;
            #1ns;

            jk_clock_checks++;
            if (q_jk !== expected_jk)
                note_failure(q, target_d);

            if (legal) begin
                legal_vectors++;
                d_checks++;
                conversion_checks++;
                if (q_d !== target_d)
                    note_failure(q, target_d);
                if (q_converted !== target_d) begin
                    conversion_mismatches++;
                    note_failure(q, target_d);
                end
                row_ok = (q_jk === target_d) &&
                         (q_d === target_d) &&
                         (q_converted === target_d);
                $display("VECTOR Q=%0b D=%0b J=%0b K=%0b JK_NEXT=%0b D_NEXT=%0b CONV_J=%0b CONV_K=%0b CONV_NEXT=%0b VERDICT=%s",
                         q, target_d, j, k, q_jk, q_d,
                         j_converted, k_converted, q_converted,
                         row_ok ? "PASS" : "FAIL");
                $fdisplay(csv_fd, "%0b,%0b,%0b,%0b,%0b,%0b,%0b,%0b,%0b,%s",
                          q, target_d, j, k, q_jk, q_d,
                          j_converted, k_converted, q_converted,
                          row_ok ? "PASS" : "FAIL");
            end else begin
                illegal_vectors++;
            end

            clk = 1'b0;
            #1ns;
        end
    endtask

    initial begin
        if (!$value$plusargs("csv=%s", csv_path))
            csv_path = "results/normal.csv";
        csv_fd = $fopen(csv_path, "w");
        if (csv_fd == 0)
            $fatal(1, "Cannot open CSV %s", csv_path);
        $fdisplay(csv_fd, "q,d,j,k,jk_next,d_next,converted_j,converted_k,converted_next,verdict");

        $display("MODEL JK characteristic Q_NEXT=J*~Q+~K*Q; conversion J=D K=~D");
        for (int qi = 0; qi < 2; qi++) begin
            for (int ji = 0; ji < 2; ji++) begin
                for (int ki = 0; ki < 2; ki++) begin
                    truth_checks++;
                    if (jk_equation(qi[0], ji[0], ki[0]) !==
                        jk_truth(qi[0], ji[0], ki[0]))
                        note_failure(qi[0], 1'b0);
                    $display("TRUTH Q=%0b J=%0b K=%0b Q_NEXT=%0b",
                             qi[0], ji[0], ki[0],
                             jk_truth(qi[0], ji[0], ki[0]));
                end
            end
        end

        for (int qi = 0; qi < 2; qi++) begin
            for (int di = 0; di < 2; di++) begin
                for (int ji = 0; ji < 2; ji++) begin
                    for (int ki = 0; ki < 2; ki++)
                        run_combination(qi[0], di[0], ji[0], ki[0]);
                end
            end
        end

        $fclose(csv_fd);
        $display("SUMMARY total_checks=%0d truth_checks=%0d jk_clock_checks=%0d legal_vectors=%0d illegal_vectors=%0d d_checks=%0d conversion_checks=%0d failures=%0d conversion_mismatches=%0d",
                 truth_checks + jk_clock_checks + d_checks + conversion_checks,
                 truth_checks, jk_clock_checks, legal_vectors, illegal_vectors,
                 d_checks, conversion_checks, failures, conversion_mismatches);

        if ((failures == 0) && (truth_checks == 8) &&
            (jk_clock_checks == 16) && (legal_vectors == 8) &&
            (illegal_vectors == 8) && (d_checks == 8) &&
            (conversion_checks == 8)) begin
            $display("TEST_PASS all 40 checks passed; every legal JK vector matches D");
            $finish;
        end else begin
            if (first_failure_seen)
                $display("FIRST_FAILURE Q=%0b D=%0b conversion_mismatches=%0d",
                         first_q, first_d, conversion_mismatches);
            $fatal(1, "TEST_FAIL exact vector or count check failed");
        end
    end
endmodule
