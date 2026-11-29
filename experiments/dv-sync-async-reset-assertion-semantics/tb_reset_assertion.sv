`timescale 1ns/1ps

module tb_reset_assertion;
    logic clk = 1'b0;
    logic rst_n = 1'b1;
    logic d = 1'b1;
    logic sync_q;
    logic async_q;

    integer checks = 0;
    integer errors = 0;
    integer sync_fall = -1;
    integer sync_rise = -1;
    integer async_fall = -1;
    integer async_rise = -1;

    sync_reset_ff u_sync (
        .clk(clk), .rst_n(rst_n), .d(d), .q(sync_q)
    );

    async_reset_ff u_async (
        .clk(clk), .rst_n(rst_n), .d(d), .q(async_q)
    );

    always #5 clk = ~clk;

    always @(sync_q) begin
        if (sync_q === 1'b0) begin
            sync_fall = $realtime;
            $display("Q_EVENT dut=sync edge=fall time_ns=%0t", $realtime);
        end else if (sync_q === 1'b1) begin
            sync_rise = $realtime;
            $display("Q_EVENT dut=sync edge=rise time_ns=%0t", $realtime);
        end
    end

    always @(async_q) begin
        if (async_q === 1'b0) begin
            async_fall = $realtime;
            $display("Q_EVENT dut=async edge=fall time_ns=%0t", $realtime);
        end else if (async_q === 1'b1) begin
            async_rise = $realtime;
            $display("Q_EVENT dut=async edge=rise time_ns=%0t", $realtime);
        end
    end

    task automatic check_bit(
        input string name,
        input logic actual,
        input logic expected
    );
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("CHECK name=%s actual=%b expected=%b verdict=FAIL",
                         name, actual, expected);
            end else begin
                $display("CHECK name=%s actual=%b expected=%b verdict=PASS",
                         name, actual, expected);
            end
        end
    endtask

    task automatic check_time(
        input string name,
        input integer actual,
        input integer expected
    );
        begin
            checks = checks + 1;
            if (actual != expected) begin
                errors = errors + 1;
                $display("CHECK name=%s actual_ns=%0d expected_ns=%0d verdict=FAIL",
                         name, actual, expected);
            end else begin
                $display("CHECK name=%s actual_ns=%0d expected_ns=%0d verdict=PASS",
                         name, actual, expected);
            end
        end
    endtask

    task automatic run_case(
        input integer case_id,
        input integer assert_offset,
        input integer release_offset
    );
        integer a_edge;
        integer r_edge;
        integer expected_sync_fall;
        integer expected_async_fall;
        integer expected_sync_rise;
        integer expected_async_rise;
        integer expected_sync_sample;
        integer expected_async_sample;
        begin
            rst_n = 1'b1;
            d = 1'b1;
            @(posedge clk);
            #1;
            check_bit($sformatf("case%0d_initial_sync", case_id), sync_q, 1'b1);
            check_bit($sformatf("case%0d_initial_async", case_id), async_q, 1'b1);

            sync_fall = -1;
            sync_rise = -1;
            async_fall = -1;
            async_rise = -1;

            // This task resumes 1 ns after a rising edge. The next edge is 9 ns away.
            a_edge = $realtime + 9;
            r_edge = a_edge + 10;
            expected_async_fall = a_edge + assert_offset;
            if (assert_offset < 0)
                expected_sync_fall = a_edge;
            else if (release_offset < 0)
                expected_sync_fall = -1;
            else
                expected_sync_fall = r_edge;

            expected_sync_sample = (release_offset < 0) ? r_edge : r_edge + 10;
            expected_async_sample = expected_sync_sample;
            if ((assert_offset > 0) && (release_offset < 0))
                expected_sync_rise = -1;
            else
                expected_sync_rise = expected_sync_sample;
            expected_async_rise = expected_async_sample;

            $display("CASE_BEGIN id=%0d A_ns=%0d R_ns=%0d assert_offset_ns=%0d release_offset_ns=%0d",
                     case_id, a_edge, r_edge, assert_offset, release_offset);
            fork
                begin
                    #(a_edge + assert_offset - $realtime);
                    rst_n = 1'b0;
                    $display("STIM action=assert time_ns=%0t", $realtime);
                end
                begin
                    #(r_edge + release_offset - $realtime);
                    rst_n = 1'b1;
                    $display("STIM action=release time_ns=%0t", $realtime);
                end
                begin
                    #(a_edge + 1 - $realtime);
                    if (assert_offset < 0) begin
                        check_bit($sformatf("case%0d_Aplus1_sync", case_id), sync_q, 1'b0);
                        check_bit($sformatf("case%0d_Aplus1_async", case_id), async_q, 1'b0);
                    end else begin
                        check_bit($sformatf("case%0d_Aplus1_sync", case_id), sync_q, 1'b1);
                        check_bit($sformatf("case%0d_Aplus1_async", case_id), async_q, 1'b1);
                    end
                end
                begin
                    #(r_edge + 1 - $realtime);
                    case (case_id)
                        0: begin
                            check_bit("case0_Rplus1_sync", sync_q, 1'b1);
                            check_bit("case0_Rplus1_async", async_q, 1'b1);
                        end
                        1: begin
                            check_bit("case1_Rplus1_sync", sync_q, 1'b0);
                            check_bit("case1_Rplus1_async", async_q, 1'b0);
                        end
                        2: begin
                            check_bit("case2_Rplus1_sync", sync_q, 1'b1);
                            check_bit("case2_Rplus1_async", async_q, 1'b1);
                        end
                        default: begin
                            check_bit("case3_Rplus1_sync", sync_q, 1'b0);
                            check_bit("case3_Rplus1_async", async_q, 1'b0);
                        end
                    endcase
                end
            join

            check_time($sformatf("case%0d_sync_reset_time", case_id),
                       sync_fall, expected_sync_fall);
            check_time($sformatf("case%0d_async_reset_time", case_id),
                       async_fall, expected_async_fall);

            #(r_edge + 11 - $realtime);
            check_time($sformatf("case%0d_sync_rise_time", case_id),
                       sync_rise, expected_sync_rise);
            check_time($sformatf("case%0d_async_rise_time", case_id),
                       async_rise, expected_async_rise);
            check_bit($sformatf("case%0d_final_sync", case_id), sync_q, 1'b1);
            check_bit($sformatf("case%0d_final_async", case_id), async_q, 1'b1);
            $display("CASE_SUMMARY id=%0d sync_reset_ns=%0d async_reset_ns=%0d sync_sample_ns=%0d async_sample_ns=%0d sync_rise_ns=%0d async_rise_ns=%0d",
                     case_id, sync_fall, async_fall,
                     expected_sync_sample, expected_async_sample,
                     sync_rise, async_rise);
        end
    endtask

    initial begin
        $timeformat(-9, 0, " ns", 10);
        $display("TEST_BEGIN synchronous_and_asynchronous_reset_four_phases");
        run_case(0, -2, -2);
        run_case(1, -2,  2);
        run_case(2,  2, -2);
        run_case(3,  2,  2);
        if (errors == 0) begin
            $display("TEST_PASS checks=%0d errors=0", checks);
            $finish;
        end else begin
            $display("TEST_FAIL checks=%0d errors=%0d", checks, errors);
            $fatal(1, "reset assertion semantic mismatch");
        end
    end
endmodule
