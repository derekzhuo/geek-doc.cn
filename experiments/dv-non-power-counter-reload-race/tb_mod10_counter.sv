`timescale 1ns/1ps

module tb_mod10_counter;

    reg clk = 1'b0;
    reg rst = 1'b0;
    reg load = 1'b0;
    reg en = 1'b0;
    reg [3:0] load_value = 4'd0;
    wire [3:0] count;

    integer vector_file;
    integer scan_count;
    integer cycle;
    integer case_id;
    integer step;
    integer rst_value;
    integer load_control;
    integer en_value;
    integer load_data;
    integer expected_count;
    integer target_flag;
    integer before_count;
    integer cycles = 0;
    integer checks = 0;
    integer target_checks = 0;
    integer errors = 0;
    reg diagnostic_printed = 1'b0;
    string vector_path;

    mod10_counter dut (
        .clk(clk),
        .rst(rst),
        .load(load),
        .en(en),
        .load_value(load_value),
        .count(count)
    );

    initial begin
        if (!$value$plusargs("VECTORS=%s", vector_path))
            $fatal(2, "missing +VECTORS=<path>");
        vector_file = $fopen(vector_path, "r");
        if (vector_file == 0)
            $fatal(2, "cannot open vector file");

        scan_count = $fscanf(vector_file, "%d %d %d %d %d %d %d %d %d %d\n",
            cycle, case_id, step, rst_value, load_control, en_value,
            load_data, expected_count, target_flag, before_count);
        while (scan_count == 10) begin
            rst = rst_value[0];
            load = load_control[0];
            en = en_value[0];
            load_value = load_data[3:0];

            #5 clk = 1'b1;
            #1;
            cycles = cycles + 1;
            checks = checks + 1;
            if (target_flag)
                target_checks = target_checks + 1;

            if (case_id == -1)
                $display("TRACE cycle=%0d rst=%0d load=%0d en=%0d load_value=%0d before=%0d after=%0d",
                    cycle, rst, load, en, load_value, before_count, count);

            if (count !== expected_count[3:0]) begin
                errors = errors + 1;
                $display("FAIL cycle=%0d case=%0d step=%0d before=%0d rst=%0d load=%0d en=%0d load_value=%0d expected=%0d got=%0d",
                    cycle, case_id, step, before_count, rst, load, en,
                    load_value, expected_count, count);
                if (!diagnostic_printed && before_count == 9 &&
                    rst == 0 && load == 1 && en == 1) begin
                    $display("DIAG reload_race count=9 rst=0 load=1 en=1 load_value=%0d expected=%0d got=%0d",
                        load_value, expected_count, count);
                    diagnostic_printed = 1'b1;
                end
            end

            #4 clk = 1'b0;
            scan_count = $fscanf(vector_file, "%d %d %d %d %d %d %d %d %d %d\n",
                cycle, case_id, step, rst_value, load_control, en_value,
                load_data, expected_count, target_flag, before_count);
        end

        if (scan_count != -1)
            $fatal(2, "malformed vector row after cycle=%0d", cycles);
        $fclose(vector_file);
        $display("TEST_SUMMARY cycles=%0d checks=%0d target=%0d errors=%0d",
            cycles, checks, target_checks, errors);
        if (errors == 0) begin
            $display("TEST_PASS");
            $finish;
        end
        else begin
            $display("TEST_FAIL");
            $fatal(1, "CHECKER_FAIL errors=%0d", errors);
        end
    end

endmodule
