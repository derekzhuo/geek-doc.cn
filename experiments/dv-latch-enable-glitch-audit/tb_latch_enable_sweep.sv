`timescale 1ns/1ps

module tb_latch_enable_sweep;
    reg d;
    reg en;
    reg rst_n;
    wire q_comb;
    wire q_filtered;
    wire en_filtered;
    integer errors;
    integer cases;
    integer first_comb;
    integer first_filtered;

    latch_comb_enable u_comb (
        .d(d), .en(en), .rst_n(rst_n), .q(q_comb)
    );

    latch_filtered_enable #(.FILTER_DELAY(4), .BYPASS_FILTER(0)) u_filtered (
        .d(d), .en(en), .rst_n(rst_n), .q(q_filtered), .en_internal(en_filtered)
    );

    task automatic sweep_width(input integer width_ns);
        reg expected_comb;
        reg expected_filtered;
        begin
            // Establish a known low output before changing the data to one.
            en = 1'b0;
            d = 1'b0;
            rst_n = 1'b0;
            #2;
            rst_n = 1'b1;
            #2;
            d = 1'b1;
            #2;

            if (width_ns > 0) begin
                en = 1'b1;
                #(width_ns);
                en = 1'b0;
            end

            // Allow the four-time-unit delayed enable and any trailing edge to settle.
            #10;
            expected_comb = (width_ns > 0);
            expected_filtered = (width_ns >= 4);
            cases = cases + 1;

            $display("CASE width=%0dns q_comb=%b q_filtered=%b en_filtered=%b expected=%b/%b",
                     width_ns, q_comb, q_filtered, en_filtered,
                     expected_comb, expected_filtered);

            if (q_comb !== expected_comb) begin
                $display("ERROR comb mismatch width=%0d observed=%b expected=%b",
                         width_ns, q_comb, expected_comb);
                errors = errors + 1;
            end
            if (q_filtered !== expected_filtered) begin
                $display("ERROR filtered mismatch width=%0d observed=%b expected=%b",
                         width_ns, q_filtered, expected_filtered);
                errors = errors + 1;
            end

            if ((width_ns > 0) && (first_comb < 0))
                first_comb = width_ns;
            if ((width_ns >= 4) && (first_filtered < 0))
                first_filtered = width_ns;
        end
    endtask

    initial begin
        $dumpfile("results/latch_enable_glitch.vcd");
        $dumpvars(0, tb_latch_enable_sweep);
        d = 1'b0;
        en = 1'b0;
        rst_n = 1'b0;
        errors = 0;
        cases = 0;
        first_comb = -1;
        first_filtered = -1;

        $display("MODEL ideal_comb_delay=0ns inertial_filter_delay=4ns timestep=1ns/1ps");
        $display("SCOPE sampled_value_after_pulse; no device minimum pulse-width claim");

        sweep_width(0);
        sweep_width(1);
        sweep_width(2);
        sweep_width(3);
        sweep_width(4);
        sweep_width(5);
        sweep_width(7);
        sweep_width(10);

        $display("BOUNDARY first_pass_comb=%0dns first_pass_filtered=%0dns",
                 first_comb, first_filtered);
        if (errors == 0) begin
            $display("RESULT PASS cases=%0d comb=all_nonzero filtered=width_ge_4ns", cases);
            $finish;
        end else begin
            $fatal(1, "RESULT FAIL errors=%0d", errors);
        end
    end
endmodule
