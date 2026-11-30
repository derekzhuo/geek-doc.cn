`timescale 1ns/1ps

module tb_pwm_update;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic wr_en = 1'b0;
    logic [2:0] wr_data = 3'd0;
    logic pwm_out;
    logic [2:0] counter;
    logic [2:0] active_compare;
    logic [2:0] pending_compare;

    logic [3:0] stimulus [0:87];
    integer sample_file;
    integer cycle_file;
    integer cycle;
    integer count;
    integer index;
    integer expected_high;
    integer actual_high;
    integer sample_errors = 0;
    integer cycle_errors = 0;
    integer ref_active = 2;
    integer ref_pending = 2;
    bit is_immediate;
    string mode;

    pwm_update dut (
        .clk(clk), .rst_n(rst_n), .wr_en(wr_en), .wr_data(wr_data),
        .pwm_out(pwm_out), .counter(counter),
        .active_compare(active_compare), .pending_compare(pending_compare)
    );

    always #5 clk = ~clk;

    initial begin
`ifdef IMMEDIATE_MODE
        is_immediate = 1'b1;
        mode = "immediate";
`else
        is_immediate = 1'b0;
  `ifdef BUG_SHADOW_BYPASS
        mode = "fault";
  `else
        mode = "shadow";
  `endif
`endif
        $readmemh("build/stimulus.hex", stimulus);
        sample_file = $fopen($sformatf("results/%0s-samples.csv", mode), "w");
        cycle_file = $fopen($sformatf("results/%0s-cycles.csv", mode), "w");
        $fdisplay(sample_file, "cycle,count,wr_en,wr_data,expected_pwm,actual_pwm,sample_ok");
        $fdisplay(cycle_file, "cycle,expected_high,actual_high,cycle_ok");
        $dumpfile($sformatf("results/%0s.vcd", mode));
        $dumpvars(0, tb_pwm_update);

        repeat (2) @(posedge clk);
        @(negedge clk);
        #1 rst_n = 1'b1;

        for (cycle = 0; cycle < 11; cycle = cycle + 1) begin
            expected_high = 0;
            actual_high = 0;
            for (count = 0; count < 8; count = count + 1) begin
                if (!((cycle == 0) && (count == 0))) begin
                    @(negedge clk);
                    #1;
                end
                index = cycle * 8 + count;
                if (counter !== count[2:0]) begin
                    $display("COUNTER_MISMATCH mode=%0s cycle=%0d expected=%0d actual=%0d",
                             mode, cycle, count, counter);
                    sample_errors = sample_errors + 1;
                end
                if ((count < ref_active) !== pwm_out)
                    sample_errors = sample_errors + 1;
                expected_high = expected_high + (count < ref_active);
                actual_high = actual_high + (pwm_out === 1'b1);
                $fdisplay(sample_file, "%0d,%0d,%0d,%0d,%0d,%0d,%0d",
                          cycle, count, stimulus[index][3], stimulus[index][2:0],
                          (count < ref_active), pwm_out,
                          ((count < ref_active) === pwm_out));

                wr_en = stimulus[index][3];
                wr_data = stimulus[index][2:0];
                if (is_immediate) begin
                    if (wr_en)
                        ref_active = wr_data;
                end else begin
                    if (count == 7)
                        ref_active = ref_pending;
                    if (wr_en)
                        ref_pending = wr_data;
                end
            end
            $fdisplay(cycle_file, "%0d,%0d,%0d,%0d",
                      cycle, expected_high, actual_high, expected_high == actual_high);
            if (expected_high != actual_high) begin
                cycle_errors = cycle_errors + 1;
                $display("HIGH_MISMATCH mode=%0s cycle=%0d expected=%0d actual=%0d",
                         mode, cycle, expected_high, actual_high);
            end
            $display("CYCLE mode=%0s id=%0d expected_high=%0d actual_high=%0d ok=%0d",
                     mode, cycle, expected_high, actual_high, expected_high == actual_high);
        end
        wr_en = 1'b0;
        $fclose(sample_file);
        $fclose(cycle_file);
        if ((sample_errors != 0) || (cycle_errors != 0))
            $fatal(1, "TEST_FAIL mode=%0s samples=88 cycles=11 sample_errors=%0d high_mismatches=%0d",
                   mode, sample_errors, cycle_errors);
        $display("TEST_PASS mode=%0s samples=88 cycles=11 sample_errors=0 high_mismatches=0", mode);
        $finish;
    end
endmodule
