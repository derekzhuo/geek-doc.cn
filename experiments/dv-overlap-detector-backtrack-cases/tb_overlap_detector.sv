`timescale 1ns/1ps

module tb_overlap_detector;
    localparam int STEPS = 96;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic bit_in = 1'b0;
    logic overlap_detect;
    logic nonoverlap_detect;
    logic [2:0] overlap_prefix;
    logic [2:0] nonoverlap_prefix;

    logic [1:0] stimulus [0:STEPS-1];
    logic [7:0] expected [0:STEPS-1];
    string stim_file;
    string expect_file;
    string csv_file;
    integer csv_fd;
    integer step;
    integer mismatches = 0;
    integer accepted = 0;
    integer resets = 0;
    integer expected_overlap_hits = 0;
    integer expected_nonoverlap_hits = 0;
    integer actual_overlap_hits = 0;
    integer actual_nonoverlap_hits = 0;

    overlap_detector_1101101 #(.OVERLAP(1'b1)) dut_overlap (
        .clk(clk), .rst_n(rst_n), .bit_in(bit_in),
        .detect(overlap_detect), .prefix_len(overlap_prefix)
    );

    overlap_detector_1101101 #(.OVERLAP(1'b0)) dut_nonoverlap (
        .clk(clk), .rst_n(rst_n), .bit_in(bit_in),
        .detect(nonoverlap_detect), .prefix_len(nonoverlap_prefix)
    );

    always #5 clk = ~clk;

    initial begin
        if (!$value$plusargs("STIM=%s", stim_file)) $fatal(2, "missing +STIM");
        if (!$value$plusargs("EXPECT=%s", expect_file)) $fatal(2, "missing +EXPECT");
        if (!$value$plusargs("CSV=%s", csv_file)) $fatal(2, "missing +CSV");
        $readmemh(stim_file, stimulus);
        $readmemh(expect_file, expected);
        csv_fd = $fopen(csv_file, "w");
        if (csv_fd == 0) $fatal(2, "cannot open CSV");
        $fdisplay(csv_fd, "step,rst_n,bit_in,overlap_detect,nonoverlap_detect,overlap_prefix,nonoverlap_prefix");

        for (step = 0; step < STEPS; step = step + 1) begin
            @(negedge clk);
            {rst_n, bit_in} = stimulus[step];
            @(posedge clk);
            #1;

            $fdisplay(csv_fd, "%0d,%0d,%0d,%0d,%0d,%0d,%0d",
                      step, rst_n, bit_in, overlap_detect, nonoverlap_detect,
                      overlap_prefix, nonoverlap_prefix);

            if (!rst_n) resets = resets + 1;
            else accepted = accepted + 1;
            expected_overlap_hits += expected[step][7];
            expected_nonoverlap_hits += expected[step][6];
            actual_overlap_hits += overlap_detect;
            actual_nonoverlap_hits += nonoverlap_detect;

            if (overlap_detect !== expected[step][7]) begin
                $display("MISMATCH step=%0d field=overlap_detect expected=%0d actual=%0d",
                         step, expected[step][7], overlap_detect);
                mismatches = mismatches + 1;
            end
            if (nonoverlap_detect !== expected[step][6]) begin
                $display("MISMATCH step=%0d field=nonoverlap_detect expected=%0d actual=%0d",
                         step, expected[step][6], nonoverlap_detect);
                mismatches = mismatches + 1;
            end
            if (overlap_prefix !== expected[step][5:3]) begin
                $display("MISMATCH step=%0d field=overlap_prefix expected=%0d actual=%0d",
                         step, expected[step][5:3], overlap_prefix);
                mismatches = mismatches + 1;
            end
            if (nonoverlap_prefix !== expected[step][2:0]) begin
                $display("MISMATCH step=%0d field=nonoverlap_prefix expected=%0d actual=%0d",
                         step, expected[step][2:0], nonoverlap_prefix);
                mismatches = mismatches + 1;
            end
        end

        $fclose(csv_fd);
        $display("SUMMARY steps=%0d accepted=%0d resets=%0d expected_overlap_hits=%0d actual_overlap_hits=%0d expected_nonoverlap_hits=%0d actual_nonoverlap_hits=%0d mismatches=%0d",
                 STEPS, accepted, resets,
                 expected_overlap_hits, actual_overlap_hits,
                 expected_nonoverlap_hits, actual_nonoverlap_hits, mismatches);
        if (mismatches != 0) begin
            $display("RESULT FAIL steps=%0d mismatches=%0d", STEPS, mismatches);
            $fatal(1, "comparison failed");
        end
        $display("RESULT PASS steps=%0d mismatches=0", STEPS);
        $finish;
    end
endmodule
