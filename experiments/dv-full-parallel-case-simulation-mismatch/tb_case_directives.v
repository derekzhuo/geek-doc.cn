`timescale 1ns/1ps
module tb_case_directives;
    reg [1:0] sel;
    reg [1:0] req;
    wire full_base_y;
    wire full_directive_y;
    wire full_fixed_y;
    wire parallel_base_y;
    wire parallel_directive_y;
    wire parallel_fixed_y;
    reg [8*16-1:0] mode;
    integer baseline_directive_diffs;
    integer spec_diffs;
    integer full_diffs;
    integer parallel_diffs;

    full_case_base u_full_base (
        .sel(sel), .y(full_base_y)
    );
    full_case_directive u_full_directive (
        .sel(sel), .y(full_directive_y)
    );
    full_case_fixed u_full_fixed (
        .sel(sel), .y(full_fixed_y)
    );
    parallel_case_base u_parallel_base (
        .req(req), .y(parallel_base_y)
    );
    parallel_case_directive u_parallel_directive (
        .req(req), .y(parallel_directive_y)
    );
    parallel_case_fixed u_parallel_fixed (
        .req(req), .y(parallel_fixed_y)
    );

    function full_reference;
        input [1:0] value;
        begin
            case (value)
                2'b00: full_reference = 1'b0;
                2'b01: full_reference = 1'b1;
                default: full_reference = 1'b0;
            endcase
        end
    endfunction

    function parallel_reference;
        input [1:0] value;
        begin
            if (value[0] === 1'b1)
                parallel_reference = 1'b0;
            else if (value[1] === 1'b1)
                parallel_reference = 1'b1;
            else
                parallel_reference = 1'b0;
        end
    endfunction

    task check_full;
        input [1:0] value;
        reg expected;
        begin
            sel = value;
            #1;
            expected = full_reference(value);
            $display("VECTOR full sel=%b base=%b directive=%b fixed=%b expected=%b",
                     sel, full_base_y, full_directive_y, full_fixed_y, expected);
            if (mode == "rtl_fault") begin
                if (full_base_y !== full_directive_y) begin
                    baseline_directive_diffs = baseline_directive_diffs + 1;
                    $display("UNEXPECTED rtl full baseline/directive sel=%b", sel);
                end
                if (full_base_y !== expected) begin
                    spec_diffs = spec_diffs + 1;
                    $display("MISMATCH rtl_full_vs_spec sel=%b expected=%b observed=%b",
                             sel, expected, full_base_y);
                end
            end else if (mode == "gate_fault") begin
                if (((^value) !== 1'bx) &&
                    (full_base_y !== full_directive_y)) begin
                    full_diffs = full_diffs + 1;
                    $display("MISMATCH gate_full_base_vs_directive sel=%b base=%b directive=%b",
                             sel, full_base_y, full_directive_y);
                end
            end else if (mode == "fixed_rtl" || ((^value) !== 1'bx)) begin
                if (full_fixed_y !== expected) begin
                    full_diffs = full_diffs + 1;
                    $display("MISMATCH fixed_full sel=%b expected=%b observed=%b",
                             sel, expected, full_fixed_y);
                end
            end
        end
    endtask

    task check_parallel;
        input [1:0] value;
        reg expected;
        begin
            req = value;
            #1;
            expected = parallel_reference(value);
            $display("VECTOR parallel req=%b base=%b directive=%b fixed=%b expected=%b",
                     req, parallel_base_y, parallel_directive_y,
                     parallel_fixed_y, expected);
            if (mode == "rtl_fault") begin
                if (parallel_base_y !== parallel_directive_y) begin
                    baseline_directive_diffs = baseline_directive_diffs + 1;
                    $display("UNEXPECTED rtl parallel baseline/directive req=%b", req);
                end
                if (parallel_base_y !== expected) begin
                    spec_diffs = spec_diffs + 1;
                    $display("MISMATCH rtl_parallel_vs_spec req=%b expected=%b observed=%b",
                             req, expected, parallel_base_y);
                end
            end else if (mode == "gate_fault") begin
                if (((^value) !== 1'bx) &&
                    (parallel_base_y !== parallel_directive_y)) begin
                    parallel_diffs = parallel_diffs + 1;
                    $display("MISMATCH gate_parallel_base_vs_directive req=%b base=%b directive=%b",
                             req, parallel_base_y, parallel_directive_y);
                end
            end else if (mode == "fixed_rtl" || ((^value) !== 1'bx)) begin
                if (parallel_fixed_y !== expected) begin
                    parallel_diffs = parallel_diffs + 1;
                    $display("MISMATCH fixed_parallel req=%b expected=%b observed=%b",
                             req, expected, parallel_fixed_y);
                end
            end
        end
    endtask

    initial begin
        if (!$value$plusargs("MODE=%s", mode))
            mode = "rtl_fault";
        baseline_directive_diffs = 0;
        spec_diffs = 0;
        full_diffs = 0;
        parallel_diffs = 0;
        sel = 2'b00;
        req = 2'b00;
        #1;

        check_full(2'b00);
        check_full(2'b01);
        check_full(2'b10);
        check_full(2'b11);
        check_full(2'b0x);
        check_full(2'b1x);
        check_full(2'bx0);
        check_full(2'bz1);

        check_parallel(2'b00);
        check_parallel(2'b01);
        check_parallel(2'b10);
        check_parallel(2'b11);
        check_parallel(2'b0x);
        check_parallel(2'b1x);
        check_parallel(2'bx0);
        check_parallel(2'bz1);

        if (mode == "rtl_fault") begin
            $display("SUMMARY rtl_fault: baseline_directive_diffs=%0d spec_diffs=%0d FAIL",
                     baseline_directive_diffs, spec_diffs);
            $fatal(1, "expected incomplete-case mismatch was detected");
        end else if (mode == "gate_fault") begin
            $display("SUMMARY gate_fault: full_diffs=%0d parallel_diffs=%0d FAIL",
                     full_diffs, parallel_diffs);
            $fatal(1, "expected synthesis-directive mismatches were detected");
        end else begin
            $display("SUMMARY %0s: full_diffs=%0d parallel_diffs=%0d %0s",
                     mode, full_diffs, parallel_diffs,
                     (full_diffs + parallel_diffs == 0) ? "PASS" : "FAIL");
            if (full_diffs + parallel_diffs != 0)
                $fatal(1, "fixed implementation differs from reference");
            $finish;
        end
    end
endmodule
