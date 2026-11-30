`timescale 1ns/1ps

module tb_nested;
    reg c0, c1, d0, d1, d2;
    wire y_nested, y_if, y_case, y_fault, y_recovered, y_expected;
    integer vector;
    integer two_errors;
    integer four_errors;
    integer fault_errors;
    integer recovery_errors;
    integer result_fd;
    reg [8*64-1:0] run_id;

    nested_ternary u_nested(c0, c1, d0, d1, d2, y_nested);
    nested_if u_if(c0, c1, d0, d1, d2, y_if);
    nested_case u_case(c0, c1, d0, d1, d2, y_case);
    nested_fault u_fault(c0, c1, d0, d1, d2, y_fault);
    nested_recovered u_recovered(c0, c1, d0, d1, d2, y_recovered);
    fixed_oracle u_oracle(c0, c1, d0, d1, d2, y_expected);

    task record_result(
        input [8*16-1:0] suite,
        input integer index,
        input actual,
        input expected,
        input [8*8-1:0] status
    );
        begin
            $fdisplay(result_fd, "RESULT run_id=%0s suite=%0s vector=%0d actual=%b expected=%b status=%0s",
                      run_id, suite, index, actual, expected, status);
        end
    endtask

    task check_two_state;
        begin
            if (y_nested !== y_expected || y_if !== y_expected || y_case !== y_expected)
                two_errors = two_errors + 1;
            if (y_fault !== y_expected) begin
                fault_errors = fault_errors + 1;
                $display("FAULT_MISMATCH vector=%0d c0=%b c1=%b d0=%b d1=%b d2=%b actual=%b expected=%b",
                         vector, c0, c1, d0, d1, d2, y_fault, y_expected);
            end
            if (y_recovered !== y_expected)
                recovery_errors = recovery_errors + 1;
            record_result("two_state", vector, y_nested, y_expected,
                          (y_nested === y_expected && y_if === y_expected && y_case === y_expected) ? "PASS" : "FAIL");
            record_result("fault", vector, y_fault, y_expected,
                          (y_fault === y_expected) ? "PASS" : "FAIL");
            record_result("recovered", vector, y_recovered, y_expected,
                          (y_recovered === y_expected) ? "PASS" : "FAIL");
        end
    endtask

    task directed_four_state(
        input vc0, input vc1, input vd0, input vd1, input vd2,
        input expected_if, input expected_case
    );
        begin
            c0 = vc0; c1 = vc1; d0 = vd0; d1 = vd1; d2 = vd2;
            #1;
            $display("X_CASE vector=%0d c0=%b c1=%b d0=%b d1=%b d2=%b nested=%b if=%b case=%b oracle=%b",
                     vector, c0, c1, d0, d1, d2, y_nested, y_if, y_case, y_expected);
            if (y_nested !== y_expected || y_if !== expected_if || y_case !== expected_case)
                four_errors = four_errors + 1;
            record_result("four_state", vector, y_nested, y_expected,
                          (y_nested === y_expected && y_if === expected_if && y_case === expected_case) ? "PASS" : "FAIL");
            vector = vector + 1;
        end
    endtask

    initial begin
        if (!$value$plusargs("RUN_ID=%s", run_id))
            run_id = "missing";
        result_fd = $fopen("results/rtl_results.tsv", "w");
        two_errors = 0; four_errors = 0; fault_errors = 0; recovery_errors = 0;
        for (vector = 0; vector < 32; vector = vector + 1) begin
            {c0, c1, d0, d1, d2} = vector[4:0];
            #1;
            check_two_state;
        end
        $display("TWO_STATE_SUMMARY vectors=32 errors=%0d fault_mismatches=%0d recovered_errors=%0d",
                 two_errors, fault_errors, recovery_errors);

        vector = 0;
        directed_four_state(1'bx, 1'b0, 1'b0, 1'b0, 1'b1, 1'b1, 1'b1);
        directed_four_state(1'bx, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1, 1'b1);
        directed_four_state(1'b0, 1'bx, 1'b0, 1'b0, 1'b1, 1'b1, 1'b1);
        directed_four_state(1'bx, 1'bx, 1'b1, 1'b1, 1'b0, 1'b0, 1'b0);
        directed_four_state(1'bz, 1'b0, 1'b0, 1'b0, 1'b1, 1'b1, 1'b1);
        directed_four_state(1'bz, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1, 1'b1);
        directed_four_state(1'bx, 1'b0, 1'b1, 1'b0, 1'b1, 1'b1, 1'b1);
        directed_four_state(1'bx, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0);
        $display("FOUR_STATE_SUMMARY vectors=8 errors=%0d", four_errors);
        $fdisplay(result_fd, "COMPLETE run_id=%0s two_state=32 four_state=8 fault=32 recovered=32", run_id);
        $fclose(result_fd);

        if (two_errors != 0 || four_errors != 0 || fault_errors != 4 || recovery_errors != 0) begin
            $display("SIM_FAIL two_errors=%0d four_errors=%0d fault_mismatches=%0d recovery_errors=%0d",
                     two_errors, four_errors, fault_errors, recovery_errors);
            $fatal(1);
        end
        $display("SIM_PASS two_state=32 four_state=8 fault_mismatches=4 recovered=32");
        $finish;
    end
endmodule
