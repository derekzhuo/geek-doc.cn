`timescale 1ns/1ps

module tb_case_matrix;
    reg         sel;
    wire [3:0]  exact_selector;
    wire [3:0]  casez_selector;
    wire [3:0]  casex_selector;
    wire [3:0]  casez_item;
    wire [3:0]  casex_item;

    integer fd;
    integer scan_count;
    integer rows;
    integer errors;
    integer header_count;
    reg [1023:0] expected_path;
    reg [2047:0] header;
    reg [3:0] expected_exact;
    reg [3:0] expected_casez_selector;
    reg [3:0] expected_casex_selector;
    reg [3:0] expected_casez_item;
    reg [3:0] expected_casex_item;
    reg seen_zero;
    reg seen_one;
    reg seen_x;
    reg seen_z;

    case_selectors dut (
        .sel(sel),
        .exact_selector(exact_selector),
        .casez_selector(casez_selector),
        .casex_selector(casex_selector),
        .casez_item(casez_item),
        .casex_item(casex_item)
    );

    task check_value;
        input [8*24-1:0] name;
        input [3:0] actual;
        input [3:0] expected;
        begin
            if (actual !== expected) begin
                $display("FAIL: selector=%b %0s actual=%0d expected=%0d",
                         sel, name, actual, expected);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        rows = 0;
        errors = 0;
        seen_zero = 0;
        seen_one = 0;
        seen_x = 0;
        seen_z = 0;
        if (!$value$plusargs("EXPECTED=%s", expected_path)) begin
            $fatal(1, "missing +EXPECTED=<csv> argument");
        end
        fd = $fopen(expected_path, "r");
        if (fd == 0) begin
            $fatal(1, "cannot open expected table");
        end
        header_count = $fgets(header, fd);
        if (header !== "selector,exact,casez_selector,casex_selector,casez_item,casex_item\n") begin
            $fatal(1, "invalid expected table header");
        end

        while (!$feof(fd)) begin
            scan_count = $fscanf(fd, "%b,%d,%d,%d,%d,%d\n",
                                 sel,
                                 expected_exact,
                                 expected_casez_selector,
                                 expected_casex_selector,
                                 expected_casez_item,
                                 expected_casex_item);
            if (scan_count == 6) begin
                case (sel)
                    1'b0: begin
                        if (seen_zero) $fatal(1, "duplicate selector 0");
                        seen_zero = 1;
                    end
                    1'b1: begin
                        if (seen_one) $fatal(1, "duplicate selector 1");
                        seen_one = 1;
                    end
                    1'bx: begin
                        if (seen_x) $fatal(1, "duplicate selector x");
                        seen_x = 1;
                    end
                    1'bz: begin
                        if (seen_z) $fatal(1, "duplicate selector z");
                        seen_z = 1;
                    end
                endcase
                #1;
                $display("ROW selector=%b exact=%0d casez=%0d casex=%0d casez_item=%0d casex_item=%0d",
                         sel, exact_selector, casez_selector, casex_selector,
                         casez_item, casex_item);
                check_value("case", exact_selector, expected_exact);
                check_value("casez selector", casez_selector, expected_casez_selector);
                check_value("casex selector", casex_selector, expected_casex_selector);
                check_value("casez item", casez_item, expected_casez_item);
                check_value("casex item", casex_item, expected_casex_item);
                rows = rows + 1;
            end else if (!$feof(fd)) begin
                $fatal(1, "malformed row in expected table, fields=%0d", scan_count);
            end
        end
        $fclose(fd);

        if (rows != 4) begin
            $fatal(1, "expected 4 selector rows, got %0d", rows);
        end
        if (!(seen_zero && seen_one && seen_x && seen_z)) begin
            $fatal(1, "selector coverage must contain 0, 1, x, and z exactly once");
        end
        if (errors != 0) begin
            $fatal(1, "oracle found %0d mismatches", errors);
        end
        $display("PASS: 20 oracle checks across 4 selector values");
        $finish;
    end
endmodule
