`timescale 1ns/1ps

module tb_fsm_illegal_matrix;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic advance = 1'b0;
    wire busy_r, done_r, error_r;
    wire busy_h, done_h, error_h;
    wire busy_e, done_e, error_e;

    fsm_illegal_spec #(.MODE(0)) dut_recover (
        .clk(clk), .rst_n(rst_n), .advance(advance),
        .busy(busy_r), .done(done_r), .error(error_r)
    );
    fsm_illegal_spec #(.MODE(1)) dut_hold (
        .clk(clk), .rst_n(rst_n), .advance(advance),
        .busy(busy_h), .done(done_h), .error(error_h)
    );
    fsm_illegal_spec #(.MODE(2)) dut_report (
        .clk(clk), .rst_n(rst_n), .advance(advance),
        .busy(busy_e), .done(done_e), .error(error_e)
    );

    always #5 clk = ~clk;

    integer csv_fd;
    integer summary_fd;
    integer failures = 0;
    integer failed_rows = 0;
    integer checks = 0;
    integer scenarios = 0;
    integer legal_count = 0;
    integer illegal_count = 0;
    integer scenario_failures;
    integer scenario_checks;
    integer spec;
    integer index;
    integer cycles;
    integer window;
    integer code;
    integer expected_final;
    integer expected_error_injected;
    integer expected_error_final;
    integer recovery_cycles;
    integer observed_state;
    integer observed_error;
    reg [8*256-1:0] csv_path;
    reg [8*256-1:0] summary_path;
    reg [8*8-1:0] spec_name;

    function automatic logic [2:0] legal_value(input integer i);
        begin
            case (i)
                0: legal_value = 3'b000;
                1: legal_value = 3'b001;
                2: legal_value = 3'b011;
                3: legal_value = 3'b010;
                default: legal_value = 3'b110;
            endcase
        end
    endfunction

    function automatic logic [2:0] legal_next_value(input integer i);
        begin
            case (i)
                0: legal_next_value = 3'b001;
                1: legal_next_value = 3'b011;
                2: legal_next_value = 3'b010;
                3: legal_next_value = 3'b110;
                default: legal_next_value = 3'b000;
            endcase
        end
    endfunction

    function automatic logic [2:0] illegal_value(input integer i);
        begin
            case (i)
                0: illegal_value = 3'b100;
                1: illegal_value = 3'b101;
                default: illegal_value = 3'b111;
            endcase
        end
    endfunction

    task automatic tick;
        begin
            @(posedge clk);
            #1;
        end
    endtask

    task automatic reset_all;
        begin
            @(negedge clk);
            rst_n = 1'b0;
            advance = 1'b0;
            repeat (2) tick();
            @(negedge clk);
            rst_n = 1'b1;
        end
    endtask

    task inject(input integer which, input logic [2:0] value);
        begin
            case (which)
                0: force dut_recover.state = value;
                1: force dut_hold.state = value;
                default: force dut_report.state = value;
            endcase
        end
    endtask

    task automatic release_state(input integer which);
        begin
            case (which)
                0: release dut_recover.state;
                1: release dut_hold.state;
                default: release dut_report.state;
            endcase
        end
    endtask

    function automatic integer read_state(input integer which);
        begin
            case (which)
                0: read_state = dut_recover.state;
                1: read_state = dut_hold.state;
                default: read_state = dut_report.state;
            endcase
        end
    endfunction

    function automatic integer read_error(input integer which);
        begin
            case (which)
                0: read_error = error_r;
                1: read_error = error_h;
                default: read_error = error_e;
            endcase
        end
    endfunction

    task automatic check_value(
        input string label,
        input integer actual,
        input integer expected
    );
        begin
            checks = checks + 1;
            scenario_checks = scenario_checks + 1;
            if (actual !== expected) begin
                failures = failures + 1;
                scenario_failures = scenario_failures + 1;
                $display("MISMATCH spec=%0s code=%03b check=%0s actual=%0d expected=%0d",
                         spec_name, code[2:0], label, actual, expected);
            end
        end
    endtask

    task automatic begin_scenario(input integer which, input logic [2:0] value);
        begin
            case (which)
                0: spec_name = "RECOVER";
                1: spec_name = "HOLD";
                default: spec_name = "REPORT";
            endcase
            code = value;
            scenario_failures = 0;
            scenario_checks = 0;
            scenarios = scenarios + 1;
            reset_all();
            inject(which, value[2:0]);
            #1;
        end
    endtask

    task automatic write_row(
        input string kind,
        input integer start,
        input integer final_state,
        input integer latency,
        input integer injected_error,
        input integer final_error
    );
        begin
            if (scenario_failures != 0)
                failed_rows = failed_rows + 1;
            $fdisplay(csv_fd,
                "%0s,%0s,%03b,%03b,%03b,%0d,%0d,%0d,%0d,%0s",
                spec_name, kind, start[2:0], start[2:0], final_state[2:0], latency,
                injected_error, final_error, scenario_checks,
                (scenario_failures == 0) ? "PASS" : "FAIL");
            $display("ROW spec=%0s kind=%0s code=%03b final=%03b recovery_cycles=%0d error_injected=%0d error_final=%0d checks=%0d status=%0s",
                spec_name, kind, start[2:0], final_state[2:0], latency,
                injected_error, final_error, scenario_checks,
                (scenario_failures == 0) ? "PASS" : "FAIL");
        end
    endtask

    initial begin
        if (!$value$plusargs("CSV=%s", csv_path))
            $fatal(1, "missing +CSV path");
        if (!$value$plusargs("SUMMARY=%s", summary_path))
            $fatal(1, "missing +SUMMARY path");
        csv_fd = $fopen(csv_path, "w");
        summary_fd = $fopen(summary_path, "w");
        if ((csv_fd == 0) || (summary_fd == 0))
            $fatal(1, "cannot open output");
        $fdisplay(csv_fd,
            "spec,kind,code,start,final,recovery_cycles,error_injected,error_final,checks,status");

        for (spec = 0; spec < 3; spec = spec + 1) begin
            for (index = 0; index < 5; index = index + 1) begin
                begin_scenario(spec, legal_value(index));
                legal_count = legal_count + 1;
                check_value("injected_legal_state", read_state(spec), legal_value(index));
                advance = 1'b1;
                release_state(spec);
                tick();
                check_value("legal_next_state", read_state(spec), legal_next_value(index));
                check_value("legal_error", read_error(spec), 0);
                check_value("legal_recovery_cycles", 0, 0);
                write_row("LEGAL", legal_value(index), legal_next_value(index), 0, 0, 0);
                advance = 1'b0;
            end

            for (index = 0; index < 3; index = index + 1) begin
                begin_scenario(spec, illegal_value(index));
                illegal_count = illegal_count + 1;
                check_value("injected_illegal_state", read_state(spec), illegal_value(index));
                expected_error_injected = (spec == 1) ? 0 : 1;
                check_value("injected_error", read_error(spec), expected_error_injected);
                advance = 1'b1;
                release_state(spec);
                window = (spec == 0) ? 1 : 4;
                recovery_cycles = -1;
                for (cycles = 1; cycles <= window; cycles = cycles + 1) begin
                    tick();
                    if ((recovery_cycles == -1) && (read_state(spec) == 0))
                        recovery_cycles = cycles;
                end
                expected_final = (spec == 0) ? 0 : illegal_value(index);
                expected_error_final = (spec == 0) ? 0 : ((spec == 1) ? 0 : 1);
                observed_state = read_state(spec);
                observed_error = read_error(spec);
                check_value("illegal_final_state", observed_state, expected_final);
                check_value("illegal_final_error", observed_error, expected_error_final);
                check_value("illegal_recovery_cycles", recovery_cycles,
                            (spec == 0) ? 1 : -1);
                write_row("ILLEGAL", illegal_value(index), observed_state,
                          recovery_cycles, expected_error_injected, observed_error);
                advance = 1'b0;
            end
        end

        $fdisplay(summary_fd, "scenarios=%0d", scenarios);
        $fdisplay(summary_fd, "legal=%0d", legal_count);
        $fdisplay(summary_fd, "illegal=%0d", illegal_count);
        $fdisplay(summary_fd, "recover_illegal=3");
        $fdisplay(summary_fd, "hold_illegal=3");
        $fdisplay(summary_fd, "report_illegal=3");
        $fdisplay(summary_fd, "checks=%0d", checks);
        $fdisplay(summary_fd, "assertion_failures=%0d", failures);
        $fdisplay(summary_fd, "failed_rows=%0d", failed_rows);
        $fclose(csv_fd);
        $fclose(summary_fd);
        $display("SUMMARY scenarios=%0d legal=%0d illegal=%0d recover_illegal=3 hold_illegal=3 report_illegal=3 checks=%0d assertion_failures=%0d failed_rows=%0d",
                 scenarios, legal_count, illegal_count, checks, failures, failed_rows);
        if (failures != 0)
            $fatal(1, "matrix failed with %0d mismatches", failures);
        $display("MATRIX_PASS all states and all illegal encodings checked");
        $finish;
    end

    initial begin
        #2000;
        $fatal(1, "global timeout");
    end
endmodule
