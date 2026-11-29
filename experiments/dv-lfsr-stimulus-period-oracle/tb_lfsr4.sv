`timescale 1ns/1ps

module tb_lfsr4;
    localparam integer MAX_STEPS = 32;

    reg        clk = 1'b0;
    reg        rst_n = 1'b1;
    reg  [3:0] init_state = 4'b0011;
    reg        alt_tap = 1'b0;
    wire [3:0] q;

    reg [3:0] history [0:MAX_STEPS];
    reg [15:0] seen_mask;
    string scenario;
    integer step;
    integer old_step;
    integer first_repeat;
    integer repeat_origin;
    integer cycle_length;
    integer unique_count;
    integer errors;
    integer space_cov_x1000;
    integer nonzero_cov_x1000;
    integer expected_repeat;
    integer expected_origin;
    integer expected_cycle;
    integer expected_unique;
    reg [15:0] expected_mask;
    integer expected_space_cov;
    integer expected_nonzero_cov;

    lfsr4 dut (
        .clk(clk),
        .rst_n(rst_n),
        .init_state(init_state),
        .alt_tap(alt_tap),
        .q(q)
    );

    always #5 clk = ~clk;

    task automatic check_int(
        input string name,
        input integer actual,
        input integer expected
    );
        begin
            if (actual !== expected) begin
                $display("CHECK name=%s actual=%0d expected=%0d verdict=FAIL", name, actual, expected);
                errors = errors + 1;
            end else begin
                $display("CHECK name=%s actual=%0d expected=%0d verdict=PASS", name, actual, expected);
            end
        end
    endtask

    task automatic check_mask(
        input string name,
        input reg [15:0] actual,
        input reg [15:0] expected
    );
        begin
            if (actual !== expected) begin
                $display("CHECK name=%s actual=%04h expected=%04h verdict=FAIL", name, actual, expected);
                errors = errors + 1;
            end else begin
                $display("CHECK name=%s actual=%04h expected=%04h verdict=PASS", name, actual, expected);
            end
        end
    endtask

    initial begin
        if (!$value$plusargs("SCENARIO=%s", scenario))
            $fatal(1, "SCENARIO is required: max, alt, or zero");

        rst_n = 1'b0;
        errors = 0;
        first_repeat = -1;
        repeat_origin = -1;
        cycle_length = -1;
        unique_count = 0;
        seen_mask = 16'h0000;

        if (scenario == "alt") begin
            alt_tap = 1'b1;
            expected_repeat = 8;
            expected_origin = 1;
            expected_cycle = 7;
            expected_unique = 8;
            expected_mask = 16'h5aac;
            expected_space_cov = 500;
            expected_nonzero_cov = 533;
        end else if (scenario == "zero") begin
            init_state = 4'b0000;
            expected_repeat = 1;
            expected_origin = 0;
            expected_cycle = 1;
            expected_unique = 1;
            expected_mask = 16'h0001;
            expected_space_cov = 62;
            expected_nonzero_cov = 0;
        end else if (scenario == "max") begin
            expected_repeat = 15;
            expected_origin = 0;
            expected_cycle = 15;
            expected_unique = 15;
            expected_mask = 16'hfffe;
            expected_space_cov = 937;
            expected_nonzero_cov = 1000;
        end else begin
            $fatal(1, "Unknown SCENARIO=%s", scenario);
        end

        // Reset loads the selected initial state. Sample it as history[0].
        #2;
        history[0] = q;
        seen_mask[q] = 1'b1;
        unique_count = 1;
        $display("STATE scenario=%s step=0 value=%0d bits=%04b", scenario, q, q);
        @(negedge clk);
        rst_n = 1'b1;

        // Stop at the first return to any earlier state, not merely to history[0].
        for (step = 1; step <= MAX_STEPS; step = step + 1) begin
            @(posedge clk);
            #1;
            history[step] = q;
            $display("STATE scenario=%s step=%0d value=%0d bits=%04b", scenario, step, q, q);
            for (old_step = 0; old_step < step; old_step = old_step + 1) begin
                if ((first_repeat < 0) && (history[old_step] == q)) begin
                    first_repeat = step;
                    repeat_origin = old_step;
                    cycle_length = step - old_step;
                    unique_count = step;
                    $display("REPEAT scenario=%s step=%0d value=%0d origin=%0d cycle=%0d unique=%0d",
                             scenario, step, q, old_step, cycle_length, unique_count);
                end
            end
            if (first_repeat < 0)
                seen_mask[q] = 1'b1;
            if (first_repeat >= 0)
                step = MAX_STEPS + 1;
        end

        if (first_repeat < 0)
            $fatal(1, "No repeated state in observation window steps=0..%0d", MAX_STEPS);

        space_cov_x1000 = unique_count * 1000 / 16;
        nonzero_cov_x1000 = (seen_mask[0] ? (unique_count - 1) : unique_count) * 1000 / 15;

        check_int("first_repeat", first_repeat, expected_repeat);
        check_int("repeat_origin", repeat_origin, expected_origin);
        check_int("cycle", cycle_length, expected_cycle);
        check_int("unique", unique_count, expected_unique);
        check_mask("state_mask", seen_mask, expected_mask);
        check_int("space_cov_x1000", space_cov_x1000, expected_space_cov);
        check_int("nonzero_cov_x1000", nonzero_cov_x1000, expected_nonzero_cov);

        $display("SUMMARY scenario=%s first_repeat=%0d repeat_origin=%0d cycle=%0d unique=%0d mask=%04h space_cov_x1000=%0d nonzero_cov_x1000=%0d errors=%0d",
                 scenario, first_repeat, repeat_origin, cycle_length, unique_count,
                 seen_mask, space_cov_x1000, nonzero_cov_x1000, errors);
        if (errors != 0) begin
            $display("TEST_FAIL scenario=%s errors=%0d", scenario, errors);
            $fatal(1, "self-check reported errors");
        end
        $display("TEST_PASS scenario=%s checks=7 errors=0", scenario);
        $finish;
    end
endmodule
