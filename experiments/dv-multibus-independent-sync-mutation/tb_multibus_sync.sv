`timescale 1ps/1ps

module tb_multibus_sync;
    localparam [3:0] OLD_WORD = 4'h3;
    localparam [3:0] NEW_WORD = 4'h4;

    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg [3:0] async_word = OLD_WORD;
    wire [3:0] sync1;
    wire [3:0] sync2;
    wire accepts_word;

    integer errors = 0;
    integer checks = 0;
    integer failed_vectors = 0;
    integer illegal_observed = 0;
    integer illegal_rejected = 0;
    integer csv;
    integer vector_errors_before;
    integer cycle_errors_before;

    independent_bit_sync dut (
        .clk(clk), .rst_n(rst_n), .async_word(async_word),
        .sync1(sync1), .sync2(sync2), .accepts_word(accepts_word)
    );

    always #5000 clk = ~clk;

    task automatic check_nibble(
        input [3:0] actual,
        input [3:0] expected,
        input integer vector_id,
        input integer rel,
        input string field_name
    );
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("MISMATCH id=%0d rel=%0d field=%s expected=%0h actual=%0h",
                         vector_id, rel, field_name, expected, actual);
            end
        end
    endtask

    task run_vector(
        input integer vector_id,
        input string vector_name,
        input integer p3,
        input integer p2,
        input integer p1,
        input integer p0
    );
        integer rel;
        reg [3:0] capture_word;
        reg [3:0] expected_source;
        reg [3:0] expected_sync1;
        reg [3:0] expected_sync2;
        reg expected_accept;
        string actual_class;
        begin
            @(negedge clk);
            rst_n = 1'b0;
            async_word = OLD_WORD;
            #1000 rst_n = 1'b1;
            repeat (3) @(posedge clk);
            #1000;
            capture_word[3] = (p3 < 0) ? NEW_WORD[3] : OLD_WORD[3];
            capture_word[2] = (p2 < 0) ? NEW_WORD[2] : OLD_WORD[2];
            capture_word[1] = (p1 < 0) ? NEW_WORD[1] : OLD_WORD[1];
            capture_word[0] = (p0 < 0) ? NEW_WORD[0] : OLD_WORD[0];
            vector_errors_before = errors;

            fork
                begin #(9000 + p3); async_word[3] = NEW_WORD[3]; end
                begin #(9000 + p2); async_word[2] = NEW_WORD[2]; end
                begin #(9000 + p1); async_word[1] = NEW_WORD[1]; end
                begin #(9000 + p0); async_word[0] = NEW_WORD[0]; end
                begin
            #10000;
            for (rel = 0; rel < 3; rel = rel + 1) begin
                if (rel > 0)
                    #10000;
                cycle_errors_before = errors;
                expected_source[3] = (rel > 0 || p3 <= 1000) ? NEW_WORD[3] : OLD_WORD[3];
                expected_source[2] = (rel > 0 || p2 <= 1000) ? NEW_WORD[2] : OLD_WORD[2];
                expected_source[1] = (rel > 0 || p1 <= 1000) ? NEW_WORD[1] : OLD_WORD[1];
                expected_source[0] = (rel > 0 || p0 <= 1000) ? NEW_WORD[0] : OLD_WORD[0];
                expected_sync1 = (rel == 0) ? capture_word : NEW_WORD;
                if (rel == 0)
                    expected_sync2 = OLD_WORD;
                else if (rel == 1)
                    expected_sync2 = capture_word;
                else
                    expected_sync2 = NEW_WORD;
                expected_accept = (expected_sync2 == OLD_WORD) || (expected_sync2 == NEW_WORD);

                check_nibble(async_word, expected_source, vector_id, rel, "source");
                check_nibble(sync1, expected_sync1, vector_id, rel, "sync1");
                check_nibble(sync2, expected_sync2, vector_id, rel, "sync2");
                check_nibble(sync2, (rel == 0) ? OLD_WORD : ((rel == 1) ? capture_word : NEW_WORD), vector_id, rel, "sampled");
                checks = checks + 1;
                if (accepts_word !== expected_accept) begin
                    errors = errors + 1;
                    $display("MISMATCH id=%0d rel=%0d field=accept expected=%0b actual=%0b",
                             vector_id, rel, expected_accept, accepts_word);
                end

                if (sync2 == OLD_WORD)
                    actual_class = "LEGAL_OLD";
                else if (sync2 == NEW_WORD)
                    actual_class = "LEGAL_NEW";
                else
                    actual_class = "ILLEGAL_MIX";
                if (actual_class == "ILLEGAL_MIX") begin
                    illegal_observed = illegal_observed + 1;
                    if (!accepts_word)
                        illegal_rejected = illegal_rejected + 1;
                end

                $display("CYCLE id=%0d name=%s rel=%0d phases=%0d:%0d:%0d:%0d source=%0h sync1=%0h sync2=%0h sampled=%0h class=%s accept=%0b verdict=%s",
                         vector_id, vector_name, rel, p3, p2, p1, p0,
                         async_word, sync1, sync2, sync2, actual_class, accepts_word,
                         (errors == cycle_errors_before) ? "PASS" : "FAIL");
                $fdisplay(csv, "%0d,%s,%0d,%0d:%0d:%0d:%0d,%0h,%0h,%0h,%0h,%s,%0b,%s",
                          vector_id, vector_name, rel, p3, p2, p1, p0,
                          async_word, sync1, sync2, sync2, actual_class, accepts_word,
                          (errors == cycle_errors_before) ? "PASS" : "FAIL");
                end
                end
            join
            if (errors != vector_errors_before)
                failed_vectors = failed_vectors + 1;
        end
    endtask

    initial begin
`ifdef BUG_IGNORE_WORD_CONSISTENCY
        csv = $fopen("results/fault.csv", "w");
`elsif RECOVERY_RUN
        csv = $fopen("results/recovery.csv", "w");
`else
        csv = $fopen("results/normal.csv", "w");
`endif
        if (csv == 0)
            $fatal(1, "cannot open CSV output");
        $fdisplay(csv, "id,name,rel,phases,source,sync1,sync2,sampled,class,accept,verdict");
        $display("CONFIG old=3 new=4 bits=4 stages=2 sample_delay_ps=1000 vectors=4 cycles_per_vector=3");

        run_vector(1, "ALL_BEFORE", -2000, -2000, -2000, -2000);
        run_vector(2, "SKEW_TO_7", -3500, -500, 500, 3500);
        run_vector(3, "SKEW_TO_0", 3500, 500, -500, -3500);
        run_vector(4, "SKEW_TO_6", 3500, -500, 500, -3500);

        $fclose(csv);
        if (errors == 0) begin
            $display("TEST_PASS checks=%0d errors=0 failed_vectors=0 vectors=4 cycles=12 illegal_observed=%0d illegal_rejected=%0d",
                     checks, illegal_observed, illegal_rejected);
            $finish(0);
        end else begin
            $display("TEST_FAIL checks=%0d errors=%0d failed_vectors=%0d vectors=4 cycles=12 illegal_observed=%0d illegal_rejected=%0d",
                     checks, errors, failed_vectors, illegal_observed, illegal_rejected);
            $finish_and_return(1);
        end
    end
endmodule
